module Mint
  class Compiler
    # The JavaScript expressions which hold the values in scope (by name).
    @values = {} of String => Compiled

    # The values an open anonymous function gets from whoever calls it (by
    # name): the functions and components it uses get these instead of the
    # values in scope where it's written (which it still reads directly).
    @cut = {} of String => Compiled

    # The variables of the hidden parameters of functions and gets.
    @parameters = {} of Ast::Node => Array(Variable)

    # The nodes which are called directly so they don't need to be bound to
    # the values in scope.
    @callees = Set(Ast::Node).new

    # The compiled default values of `with` items: a node is compiled once,
    # but a default is used by every entry point which needs the value.
    @default_values = {} of Ast::WithItem => Compiled

    def compile(node : Ast::With, for_function = false) : Compiled
      compile node do
        # In an open function the values come from whoever calls it.
        values =
          @values.merge(node.items.compact_map do |item|
            @cut[item.name.value]?.try { |value| {item.name.value, value} }
          end.to_h)

        with_values(values) do
          compile node.body, for_function: for_function
        end
      end
    end

    def compile(node : Ast::Provide, for_function = false) : Compiled
      compile node do
        values =
          @values.dup

        # The values are evaluated outside of the block.
        statements =
          node.fields.compact_map do |field|
            next unless key = field.key

            variable =
              Variable.new

            values[key.value] = [variable] of Item
            js.const(variable, compile(field.value))
          end

        provided =
          node.names.to_set

        body =
          with_values(values) do
            with_cut(@cut.reject { |name, _| provided.includes?(name) }) do
              compile(node.body, for_function: true)
            end
          end

        if for_function
          js.statements(statements + [body])
        elsif Js.async?(statements)
          # An `await` in the values belongs to the enclosing block, so they
          # are awaited there and the body (which can be async on its own)
          # is a function of them: `(await (async () => {...})())()`.
          values =
            js.iif do
              js.statements(statements + [js.return(js.arrow_function { body })])
            end

          ["(", Await.new, " "] + values + [")()"]
        else
          js.iif { js.statements(statements + [body]) }
        end
      end
    end

    # Compiles the block with the given values in scope.
    def with_values(values : Hash(String, Compiled), &)
      previous = @values
      @values = values
      yield
    ensure
      @values = previous.not_nil!
    end

    # Compiles the block with the given values of an open function.
    def with_cut(values : Hash(String, Compiled), &)
      previous = @cut
      @cut = values
      yield
    ensure
      @cut = previous.not_nil!
    end

    # Returns the JavaScript expression which holds the value.
    def value(name : String) : Compiled
      @values[name]? || unreachable!("Value is not in scope: #{name}")
    end

    # Returns the JavaScript expression which holds the value to give to
    # something that needs it: in an open function the value whoever calls
    # the function gives.
    def need_value(name : String) : Compiled
      @cut[name]? || value(name)
    end

    # Returns an object of the values to give to an open function.
    def needs_object(names : Array(String)) : Compiled
      js.object(names.to_h { |name| {name.as(Item), need_value(name)} })
    end

    # Wraps an open function which lands where it's closed (it's called with
    # the values given here) or in an open parameter which doesn't give every
    # value it needs (the values given here are the defaults).
    def wrap_open(node : Ast::Node, value : Compiled) : Compiled
      return value unless wrapper = artifacts.wrappers[node]?

      names, open, arity =
        wrapper

      arguments =
        Array(Compiled).new(arity) { [Variable.new] of Item }

      given =
        needs_object(names)

      needs =
        Variable.new

      mark =
        Variable.count

      own =
        arguments.each_with_object([] of Variable | Ast::Node) do |argument, memo|
          memo << argument.first.as(Variable)
        end

      own << needs

      wrapped =
        closure(node, node, mark, own, open ? arguments + [[needs] of Item] : arguments) do
          if open
            js.return(js.call(value, arguments + [js.call("Object.assign", [given, [needs] of Item])]))
          else
            js.return(js.call(value, arguments + [given]))
          end
        end

      # In inline JavaScript it can be followed by anything (a call).
      if (parent = node.parent).is_a?(Ast::Interpolation) && parent.parent.is_a?(Ast::Js)
        ["("] + wrapped + [")"]
      else
        wrapped
      end
    end

    # Returns the values in scope of a top-level node. Components and
    # functions get theirs as hidden properties and parameters (the default
    # values of an entry point are their JavaScript defaults), every other
    # entry point (a global component too) uses the default values of what
    # it needs.
    def unit_values(node : Ast::Node) : Hash(String, Compiled)
      case node
      when Ast::Component
        default_values(node).merge(component_values(node))
      when Ast::Function, Ast::Get
        parent = node.parent

        # A member of an instance reads the values of the component through
        # the instance; what it needs as a parameter (passed down to it, to
        # give to something below) is the parameter.
        if instance = instance_of(node)
          instance_members(instance).merge(
            hidden_names(node)
              .zip(parameter_variables(node))
              .to_h { |(name, variable)| {name, [variable] of Item} })
        elsif parent.is_a?(Ast::Component) && (node.in?(artifacts.shortcuts) ||
              (node.is_a?(Ast::Function) && node.name.value.in?(TypeChecker::LIFECYCLE_FUNCTIONS)))
          default_values(parent).merge(component_values(parent))
        else
          hidden_names(node)
            .zip(parameter_variables(node))
            .to_h { |(name, variable)| {name, [variable] of Item} }
        end
      when Ast::Constant, Ast::State
        if instance = instance_of(node)
          default_values(node).merge(instance_members(instance))
        elsif (parent = node.parent).is_a?(Ast::Component)
          default_values(parent).merge(component_values(parent))
        else
          default_values(node)
        end
      else
        default_values(node)
      end
    end

    # Returns the topmost node a node is in (its unit if it's in nothing
    # which is a unit, like the value of a translation).
    def top_node(node : Ast::Node) : Ast::Node
      while parent = node.parent
        node = parent
      end

      node
    end

    # Returns the default values of the values an entry point needs (which
    # nothing provides to it).
    def default_values(node : Ast::Node) : Hash(String, Compiled)
      (artifacts.defaults[node]? || {} of String => Ast::WithItem)
        .compact_map do |name, item|
          item.default.try do |value|
            {name, @default_values[item] ||= compile(value)}
          end
        end
        .to_h
    end

    # Returns the values of a component (which it gets as hidden properties).
    def component_values(node : Ast::Component) : Hash(String, Compiled)
      (artifacts.requirements[node]? || [] of String)
        .to_h { |name| {name, [HiddenProp.new(node, name)] of Item} }
    end

    # Returns the names of the values a function or get takes as hidden
    # parameters.
    def hidden_names(node : Ast::Node) : Array(String)
      if node.in?(artifacts.shortcuts)
        [] of String
      elsif instance_of(node) && node.is_a?(Ast::Function) &&
            node.name.value.in?(TypeChecker::LIFECYCLE_FUNCTIONS)
        # The component calls them itself, without arguments: they read
        # every value through the instance.
        [] of String
      else
        artifacts.requirements[node]? || [] of String
      end
    end

    def parameter_variables(node : Ast::Node) : Array(Variable)
      @parameters[node] ||= hidden_names(node).map { Variable.new }
    end

    # Returns the hidden parameters of a function or get (with the default
    # values of an entry point as their defaults).
    def hidden_parameters(node : Ast::Node) : Array(Compiled)
      defaults =
        default_values(node)

      hidden_names(node).zip(parameter_variables(node)).map do |(name, variable)|
        if value = defaults[name]?
          js.assign([variable] of Item, value)
        else
          [variable] of Item
        end
      end
    end

    # Returns the hidden properties of a component (with the default values
    # of an entry point as their defaults).
    def hidden_props(node : Ast::Component) : Array(Compiled)
      defaults =
        default_values(node)

      component_values(node).map do |name, value|
        if default = defaults[name]?
          js.assign(value, default)
        else
          value
        end
      end
    end

    # Returns the values for the hidden parameters of a function or get.
    def hidden_arguments(node : Ast::Node) : Array(Compiled)
      hidden_names(node).map { |name| need_value(name) }
    end

    # Binds the values in scope to a function which is used as a value.
    def bind(node : Ast::Node, reference : Ast::Node, compiled : Compiled) : Compiled
      arguments =
        hidden_arguments(node)

      if arguments.empty? || @callees.includes?(reference)
        compiled
      else
        rest =
          ["..."] + [Variable.new] of Item

        mark =
          Variable.count

        closure("bind #{reference.object_id}", reference, mark, [rest.last.as(Variable)] of Variable | Ast::Node, [rest]) do
          js.return(js.call(compiled, arguments + [rest]))
        end
      end
    end

    # Returns the function of a callee if it takes hidden parameters.
    def callee(node : Ast::Node) : Ast::Node?
      case node
      when Ast::Variable, Ast::Access
        case item = variables[node]?.try(&.[0])
        when Ast::Function
          item unless hidden_names(item).empty?
        end
      end
    end

    # Returns the values a component gives to the content of an Html
    # property, if any.
    def slot_names(node : Ast::Node?) : Array(String)?
      case node
      when Ast::Property
        artifacts.slots[node]?
      end
    end

    # Compiles the content of an Html property as a function of the values
    # the component gives to it.
    def slot(names : Array(String), key : Ast::Node, &) : Compiled
      variables =
        names.map { Variable.new }

      mark =
        Variable.count

      values =
        @values.merge(names.zip(variables).to_h { |(name, variable)| {name, [variable] of Item} })

      body =
        with_values(values) do
          with_cut(@cut.reject { |name, _| names.includes?(name) }) { yield }
        end

      closure(key, key, mark, variables.map { |variable| variable.as(Variable | Ast::Node) }, variables.map { |variable| [variable] of Item }) do
        js.return(body)
      end
    end

    # Binds a function or get accessed through a reference to a component:
    # the values provided around the access take precedence, otherwise the
    # values of the component are used.
    def bind_exposed(node : Ast::Node, access : Ast::Node) : Compiled
      overrides =
        artifacts.overrides[access]? || Set(String).new

      arguments =
        (artifacts.requirements[node]? || [] of String).map do |name|
          if overrides.includes?(name)
            need_value(name)
          else
            ["undefined"] of Item
          end
        end

      while arguments.last? == ["undefined"]
        arguments.pop
      end

      js.call([node] of Item, arguments)
    end
  end
end
