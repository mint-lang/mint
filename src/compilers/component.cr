module Mint
  class Compiler
    def resolve(node : Ast::Component)
      resolve node do
        instanced = instanced?(node)

        # The object of the instance: the render holds it in `object`, the
        # callback which makes it in `inner` (the members are made there, and
        # capture it: the render's variable doesn't exist yet).
        object = Variable.new
        inner = Variable.new

        previous_instance = @instance
        @instance = Instance.new(node, object) if instanced

        begin
          resolve_instance(node, object, inner, instanced)
        ensure
          @instance = previous_instance
        end
      end
    end

    # Compiles a component. In one which has an instance (`instanced`) the
    # functions of its members are made once, in `object`.
    private def resolve_instance(
      node : Ast::Component,
      object : Variable,
      inner : Variable,
      instanced : Bool,
    )
      node.styles.each do |style|
        next unless style.in?(checked)
        style_builder.process(style, node.name.value.gsub('.', '·'))
      end

      styles =
        node.styles.compact_map do |style_node|
          next unless style_node.in?(checked)
          style_builder.compile_style(style_node, self)
        end

      did_update = nil
      unmount = nil
      render = nil
      mount = nil

      functions =
        node.functions.compact_map do |function|
          case function.name.value
          when "componentDidUpdate"
            did_update = function
            nil
          when "componentWillUnmount"
            unmount = function
            nil
          when "componentDidMount"
            mount = function
            nil
          when "render"
            render = function
            nil
          else
            as_member(node, inner) { resolve function }
          end
        end

      # In an instance the functions of the component itself are members
      # like the others.
      lifecycle =
        if instanced
          [mount, unmount, did_update, render].compact.map do |function|
            as_member(node, inner) { resolve function }
          end
        else
          [] of Tuple(Ast::Node, Id, Compiled)?
        end

      constants =
        resolve node.constants

      states =
        resolve node.states

      gets =
        as_member(node, inner) { resolve node.gets }

      refs =
        node.refs.to_h.keys.map do |ref|
          method =
            if node.global?
              Builtin::Signal
            else
              Builtin::UseRefSignal
            end

          {node, ref, js.call(method, [js.new(nothing, [] of Compiled)] of Compiled)}
        end

      children_prop = nil

      # The values of the component come first so the defaults of the
      # properties can use them.
      hidden_props =
        hidden_props(node)

      properties =
        hidden_props + node.properties.map do |prop|
          name =
            if prop.name.value == "children"
              children_prop = prop unless slot_names(prop)
              ["children: ", prop] of Item
            else
              [prop] of Item
            end

          if default = prop.default
            # A default is evaluated in the parameters, before the instance
            # exists: its closures which capture anything are not tagged (see
            # `closure`).
            value =
              begin
                @in_default = true
                compile(default)
              ensure
                @in_default = false
              end

            # The content of an Html property which gets values from the
            # component is a function of them, so is the default.
            if slot_names(prop)
              value = js.arrow_function { js.return(value) }
            end

            js.assign(name, value)
          else
            name
          end
        end

      # The children property needs to be normalized at runtime so that empty
      # values (`null`) and fragments are not counted as normal items when
      # using functions like `Array.map` or `Array.intersperse`.
      normalize_children =
        if prop = children_prop
          [js.assign([prop] of Item,
            js.call(Builtin::NormalizeChildren, [[prop] of Item]))]
        else
          [] of Compiled
        end

      exposed =
        if components_touched.includes?(node) && instanced
          # The instance is what a reference to the component gives.
          properties << ["_"] of Item

          [js.ternary(["_"] of Item, js.call(["_"] of Item, [[object] of Item]), js.null)]
        elsif components_touched.includes?(node)
          items =
            (refs + states + gets + functions + constants)
              .compact
              .map do |item|
                exposed_item(node, item[1])
              end

          variable =
            Variable.new

          properties << ["_"] of Item
          [
            # The exposed object is the same in every render (so the
            # reference does not change) but its items are from the
            # current render (so they see the current values).
            js.const(variable, js.call(Builtin::UseMemo, [
              js.arrow_function { js.return(js.object({} of Item => Compiled)) },
              js.array([] of Compiled),
            ])),
            unless items.empty?
              js.call("Object.assign", [
                [variable] of Item,
                js.object_destructuring(items),
              ])
            end,
            js.ternary(
              ["_"] of Item,
              js.call(["_"] of Item, [[variable] of Item]),
              js.null),
          ].compact
        end || [] of Compiled

      arguments =
        unless properties.empty?
          [js.object_destructuring(properties)]
        end

      # Each `use` gets its own id, so a component can subscribe to the
      # same provider more than once (subscriptions are keyed by the id).
      ids =
        [] of Tuple(Ast::Node, Id, Compiled)

      provider_effects =
        node.uses.map do |use|
          id = Variable.new

          method =
            if node.global?
              Builtin::Uuid
            else
              Builtin::UseId
            end

          ids << {
            node.as(Ast::Node),
            id.as(Id),
            js.call(method, [] of Compiled),
          }

          condition =
            use.condition

          data =
            through_instance(node, if condition
              js.ternary(compile(condition), compile(use.data), js.null)
            else
              compile(use.data)
            end)

          js.call(lookups[use][0], [
            [id] of Item,
            js.arrow_function { js.return(data) },
          ])
        end

      effect =
        if mount || unmount
          body = [] of Compiled

          if instanced
            body << js.call(member(object, mount), [] of Compiled) if mount
            body << js.return(member(object, unmount)) if unmount
          else
            body << ["("] + compile_function(mount, skip_const: true) + [")()"] if mount
            body << js.return(compile_function(unmount, skip_const: true)) if unmount
          end

          [
            js.call(Builtin::UseEffect, [
              js.arrow_function([] of Compiled) { js.statements(body) },
              ["[]"] of Item,
            ]),
          ]
        else
          [] of Compiled
        end

      update_effect =
        if did_update
          [
            js.call(Builtin::UseDidUpdate, [
              instanced ? member(object, did_update) : compile_function(did_update, skip_const: true),
            ]),
          ]
        else
          [] of Compiled
        end

      sizes =
        node.sizes
          .uniq do |size|
            case item = lookups[size]?
            when Tuple(Ast::Node, Ast::Node?)
              item[0]
            end
          end
          .compact_map do |size|
            case item = lookups[size]?
            when Tuple(Ast::Node, Ast::Node?)
              case element = item[0]
              when Ast::HtmlElement
                item =
                  (self.sizes[element] ||= Size.new)

                {node, item, js.call(Builtin::UseDimensions, [
                  [element.ref.as(Ast::Node)] of Item,
                  [dom_get_dimensions] of Item,
                  just,
                  nothing,
                ])}
              end
            end
          end

      if instanced
        members = [] of Tuple(Ast::Node, Id, Compiled)

        {functions, gets.compact, lifecycle.compact}.each do |group|
          group.each { |(_, id, value)| members << {node.as(Ast::Node), id, value} }
        end

        # Every value of the instance is (re)assigned in each render, before
        # it is read: the properties first (as cells, which those who read
        # them subscribe to), then what the component makes (the states and
        # refs are hooks, so in the same order every render).
        given = [] of Item

        node.properties.each { |property| given << property }
        component_values(node).each_value { |value| given << value.first }

        assigned = [] of Compiled

        unless given.empty?
          assigned << js.call(Builtin::Cells, [
            [object] of Item,
            js.object(given.to_h { |item| {item, ["0"] of Item} }),
          ])

          given.each do |item|
            assigned << js.assign(member(object, item) + [".value"] of Item, [item] of Item)
          end
        end

        {refs, states, constants, sizes}.each do |group|
          group.compact.each do |(_, id, value)|
            assigned << js.assign(member(object, id), through_instance(node, value))
          end
        end

        styles.compact.each do |(_, id, value)|
          assigned << js.assign(member(object, id), through_instance(node, value))
        end

        # The ids of the `use`s are locals of the render.
        plain = [] of Tuple(Ast::Node, Id, Compiled)
        ids.compact.each { |item| plain << item }

        statements = [] of Compiled
        statements.concat(normalize_children)
        statements.concat(assigned)
        statements << js.constants(plain.map { |(_, id, value)| {node.as(Ast::Node), id, through_instance(node, value)} }) unless plain.empty?
        exposed.each { |item| statements << through_instance(node, item) }
        statements.concat(effect)
        statements.concat(update_effect)
        provider_effects.each { |item| statements << through_instance(node, item) }
        statements << js.return(js.call(member(object, render.not_nil!), [] of Compiled))

        add([
          {
            node,
            node,
            instance_function(node, object, inner, members, arguments, statements),
          },
        ])
      else
        items =
          (refs + states + gets + functions + styles + constants +
            ids + sizes).compact

        items, body =
          if node.global?
            {
              items,
              normalize_children + exposed + effect + update_effect + provider_effects,
            }
          else
            constants =
              if items.empty?
                [] of Compiled
              else
                [js.constants(items)]
              end

            {
              [] of Tuple(Ast::Node, Id, Compiled),
              normalize_children + constants + exposed + effect + update_effect + provider_effects,
            }
          end

        add(items + [
          {
            node,
            node,
            compile_function(
              render.not_nil!,
              contents: js.statements(body),
              skip_const: true,
              args: arguments,
            ),
          },
        ])
      end
    end

    # Resolves a member of an instance as it is made, in the callback which
    # makes the object: what it reads through it is `inner`.
    private def as_member(component : Ast::Component, inner : Variable, &)
      return yield unless instanced?(component)

      previous = @instance
      @instance = Instance.new(component, inner)
      yield
    ensure
      @instance = previous
    end

    # Returns the reference to a member of the instance.
    private def member(instance : Variable, id : Item) : Compiled
      ([instance, "."] of Item) + [id] of Item
    end

    # The function of a component which has an instance: it makes the object
    # once (the functions and gets of the members), and in every render it
    # assigns the values of the instance to it, then runs the given statements
    # and returns what `render` gives.
    private def instance_function(
      node : Ast::Component,
      object : Variable,
      inner : Variable,
      members : Array(Tuple(Ast::Node, Id, Compiled)),
      arguments : Array(Compiled)?,
      statements : Array(Compiled),
    ) : Compiled
      make =
        js.arrow_function do
          js.statements([
            js.const(inner, js.call(Builtin::Instance, [
              js.object(members.to_h { |(_, id, value)| {id.as(Item), value} }),
            ])),
            js.return([inner] of Item),
          ])
        end

      body_items = [] of Compiled
      body_items << js.const(object, js.call(Builtin::UseMemo, [make, js.array([] of Compiled)]))
      body_items.concat(statements)

      body =
        js.statements(body_items)

      [SourceMapped.new(value: js.arrow_function(arguments || [] of Compiled) { body }, node: node)] of Item
    end

    # Returns an exposed item of a component (accessible through a reference
    # to it). Functions and gets which take values are exposed as binders:
    # they take values (or `undefined` to use the values of the component)
    # and return the bound function.
    def exposed_item(node : Ast::Component, id : Id) : Compiled
      names =
        case id
        when Ast::Function, Ast::Get
          hidden_names(id)
        end

      if names && !names.empty?
        values =
          default_values(node).merge(component_values(node))

        variables =
          names.map do |name|
            variable =
              [Variable.new] of Item

            if value = values[name]?
              js.assign(variable, value)
            else
              variable
            end
          end

        arguments =
          variables.map { |item| [item.first] of Item }

        rest =
          ["..."] + [Variable.new] of Item

        binder =
          js.arrow_function(variables) do
            js.return(js.arrow_function([rest]) do
              js.return(js.call([id] of Item, arguments + [rest]))
            end)
          end

        ([id, js.optimize? ? ":" : ": "] of Item) + binder
      else
        [id] of Item
      end
    end
  end
end
