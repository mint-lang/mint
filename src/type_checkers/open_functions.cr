module Mint
  class TypeChecker
    # Open function types (`Function(Html) with *`): the values the functions
    # of such a type need are given by whoever calls them, not taken where the
    # functions are written. A value lands in an open type when it's passed
    # where one is declared (an argument, a property, a state, a field).
    #
    # The open type of a parameter or property is given per call: the function
    # (or component) gives the values it provides where it calls the passed
    # function and the caller gives the rest. Any other open type stores
    # functions: whoever calls a stored function gives every value it needs
    # (the stored open type is a unit in the requirements).
    #
    # An open type which lists its needs (`Function(Html) with { item : T }`)
    # works like a stored one wherever it is: whoever calls its functions
    # gives exactly the listed values, and a function which needs an other
    # value can't go there.

    # Returns the parameter or property an open type belongs to (its values
    # are given per call), if any.
    def call_slot(origin : Ast::Node) : Ast::Node?
      return if listed_names(origin)

      current = origin

      while parent = current.parent
        case parent
        when Ast::Argument, Ast::Property
          return parent
        when Ast::Type
          current = parent
        else
          return
        end
      end
    end

    # Returns the names an open type lists (`nil` if it doesn't list them).
    def listed_names(origin : Ast::Node?) : Set(String)?
      case origin
      when Ast::Type
        origin.needs.try(&.map(&.name.value).to_set)
      end
    end

    # The needs an open type lists: whoever calls its functions gives them.
    def listed_requirements : Requirements
      ast.nodes.select(Ast::Type).each_with_object(Requirements.new) do |type, memo|
        next unless items = type.needs
        next unless cache.has_key?(type)

        memo[type] =
          items.to_h { |item| {item.name.value, Need.new(cache[item], item)} }
      end
    end

    # Returns the open type of the node if it's an open function.
    def open_origin(node : Ast::Node) : Ast::Node?
      return unless type = cache[node]?

      case pruned = Comparer.prune(type)
      when Type
        pruned.origin if pruned.name == "Function"
      end
    end

    # Returns the open function type a value lands in when it's passed where
    # a type is declared, or `nil` for a closed one. Returns `nil` if the value
    # isn't passed anywhere like that (it keeps its own type).
    def landing(node : Ast::Node) : Tuple(Ast::Node?)?
      landing_type(node).try { |item| {type_origin(item[0])} }
    end

    # Returns the declared type a value lands in (`nil` when it's unknown but
    # closed), or `nil` if it's not passed where a type is declared.
    def landing_type(node : Ast::Node) : Tuple(Checkable?)?
      return if callee?(node)

      case parent = node.parent
      when Ast::CommentedExpression
        landing_type(parent) if parent.expression == node
      when Ast::Pipe
        # The argument of a pipe is an argument of the call it builds.
        if parent.argument == node && artifacts.landings.has_key?(node)
          {artifacts.landings[node]}
        end
      when Ast::ParenthesizedExpression
        landing_type(parent)
      when Ast::Statement
        # The last expression of a block is the value of the block.
        return unless parent.expression == node
        return if parent.target

        case block = parent.parent
        when Ast::Block
          landing_type(block) if block.expressions.last? == parent
        end
      when Ast::ReturnCall
        # A value returned early is the value of the block it returns from.
        case block = parent.statement.try(&.parent)
        when Ast::Block
          landing_type(block)
        end
      when Ast::If
        # A branch of an `if` is its value.
        landing_type(parent) if parent.branches[0] == node || parent.branches[1] == node
      when Ast::CaseBranch
        # A branch of a `case` is its value.
        case item = parent.parent
        when Ast::Case
          landing_type(item) if parent.expression == node
        end
      when Ast::Function, Ast::InlineFunction
        # The value of a function lands in its return type (if declared).
        return unless parent.body == node
        parent.type.try { |type| {cache[type]?} }
      when Ast::Property
        # The default value of a property lands in its type.
        {cache[parent]?} if parent.default == node
      when Ast::ArrayLiteral
        # An item of an array lands in the type of the items.
        array_item_landing(parent)
      when Ast::For
        # The body of a `for` gives the items of the array it makes.
        array_item_landing(parent) if parent.body == node
      when Ast::Field
        return unless parent.value == node

        if (call = parent.parent).is_a?(Ast::Call)
          if landed = tag_landing(call, parent)
            return landed
          end
        end

        if artifacts.landings.has_key?(node)
          return {artifacts.landings[node]}
        end

        return unless key = parent.key.try(&.value)

        case record = parent.parent
        when Ast::Record
          if (call = record.parent).is_a?(Ast::NextCall)
            state =
              case entity = call.entity
              when Ast::Component, Ast::Store, Ast::Provider
                entity.states.find(&.name.value.==(key))
              end

            state.try { |item| {cache[item]?} }
          else
            case type = cache[record]?
            when Record
              type.fields[key]?.try { |item| {item.as(Checkable?)} }
            end
          end
        end
      when Ast::HtmlAttribute
        return unless parent.value == node

        case parent.parent
        when Ast::HtmlComponent
          case property = lookups[parent]?.try(&.[0])
          when Ast::Property
            {cache[property]?}
          end
        when Ast::HtmlElement
          # The browser calls event handlers: it can't give values.
          {nil.as(Checkable?)}
        end
      end
    end

    # Returns the type the items of an array land in, if the array (made by
    # the node) lands in a declared one.
    def array_item_landing(node : Ast::Node) : Tuple(Checkable?)?
      landing_type(node).try do |item|
        case type = item[0].try { |value| Comparer.prune(value) }
        when Type
          {type.parameters.first?} if type.name == "Array"
        end
      end
    end

    # A bare tag (`Item(id, () { … })`) has no declared parameters of its own:
    # it's matched to a variant of the type the call lands in. Returns the type
    # the argument (the field) lands in: the parameter of that variant.
    def tag_landing(call : Ast::Call, field : Ast::Field) : Tuple(Checkable?)?
      return unless (expression = call.expression).is_a?(Ast::Variable)
      return if variables.has_key?(expression)
      return unless @tags.includes?(expression.value)

      case type = landing_type(call).try(&.[0]).try { |item| Comparer.prune(item) }
      when Type
        return unless variant = type.variants.find(&.name.==(expression.value))

        return unless index = call.arguments.index(&.same?(field))

        # Like a call of the variant itself (see `record_landings`).
        case declared = variant.parameters[index]?
        when Type
          {declared.as(Checkable?)}
        end
      end
    end

    # Returns the open type of a function type, if it's one.
    def type_origin(type : Checkable?) : Ast::Node?
      case pruned = type.try { |item| Comparer.prune(item) }
      when Type
        pruned.origin if pruned.name == "Function"
      end
    end

    # The values whose type is an open function type (references to open
    # parameters and properties, stored functions read from a state or a
    # field) with their open type.
    def open_values : Array(Tuple(Ast::Node, Ast::Node))
      @open_values ||=
        (ast.nodes + calls).uniq.compact_map do |node|
          next unless node.is_a?(Ast::Variable) ||
                      node.is_a?(Ast::Access) ||
                      node.is_a?(Ast::Call)
          next unless cache.has_key?(node)

          # A variable which is not a reference declares a name (`for item of
          # items`), it's not a use.
          next if node.is_a?(Ast::Variable) && !variables.has_key?(node)

          # The field of an access is part of the access.
          parent = node.parent
          next if parent.is_a?(Ast::Access) && parent.field == node

          open_origin(node).try { |origin| {node.as(Ast::Node), origin} }
        end
    end

    @open_values : Array(Tuple(Ast::Node, Ast::Node))?

    # Returns whether the node is the function a call calls (the parent of
    # the node can be an other node, the call is built around it later).
    def callee?(node : Ast::Node) : Bool
      (@callees ||= calls.map(&.expression).to_set)
        .includes?(node)
    end

    @callees : Set(Ast::Node)?

    # Returns the calls of the program: the parsed ones and the ones pipes
    # build (those are not in the nodes of the AST).
    def calls : Array(Ast::Call)
      @calls ||=
        ast.nodes.select(Ast::Call) + ast.nodes.select(Ast::Pipe).map(&.call)
    end

    @calls : Array(Ast::Call)?

    # Returns where an open function value lands, a use which is not
    # recognized (it's not called and not passed where a type is declared,
    # e.g. used in inline JavaScript, in parentheses or passed to a generic
    # parameter) closes it there: it's given every value it needs there.
    def use_landing(node : Ast::Node) : Tuple(Ast::Node?)?
      return if callee?(node)
      landing(node) || {nil.as(Ast::Node?)}
    end

    # Returns the names a function (or component) gives where it calls a
    # function passed to its open parameter (`nil` is every name): the ones
    # the layers around the call provide, but an open function the call is
    # in runs where it's called, so only the layers in it count, and the
    # names whoever calls it gives (for a function passed to an open
    # parameter, the layers around it count too).
    def available_names(node : Ast::Node) : Set(String)?
      layers = surroundings(node)[1]
      result = Set(String).new
      current = node

      while (parent = current.parent) && !unit?(parent)
        if parent.is_a?(Ast::InlineFunction) &&
           (land = landing(parent)) && (origin = land[0])
          inside, layers =
            layers.partition { |layer| inside?(layer[0], parent) }

          inside.each { |layer| result.concat(layer[1].keys) }

          return result unless call_slot(origin)
          return unless given = @guaranteed.fetch(origin, nil)

          result.concat(given)
        end

        current = parent
      end

      layers.each { |layer| result.concat(layer[1].keys) }
      result
    end

    # Returns the names given where a function passed to an open parameter
    # is called (or closed): the ones a layer provides there or an open
    # function the call is in gets from whoever calls it.
    def given_names(node : Ast::Node) : Array(String)
      layers =
        surroundings(node)[1]

      candidates =
        layers.flat_map(&.[1].keys).to_set

      current = node

      while (parent = current.parent) && !unit?(parent)
        @cut_names[parent]?.try { |names| candidates.concat(names) } if parent.is_a?(Ast::InlineFunction)
        current = parent
      end

      candidates.select do |name|
        layer, function = giving_layer(node, layers, name)
        layer || (function && @cut_names[function]?.try(&.includes?(name)))
      end.sort!
    end

    # The union of two sets of names where `nil` is every name.
    def union(first : Set(String)?, second : Set(String)?) : Set(String)?
      first + second if first && second
    end

    # The intersection of two sets of names where `nil` is every name.
    def intersect(first : Set(String)?, second : Set(String)?) : Set(String)?
      if first.nil?
        second
      elsif second.nil?
        first
      else
        first & second
      end
    end

    # Computes what the functions give to the functions passed to their open
    # parameters (and components to their open properties): the names they
    # provide everywhere they call them. Then the anonymous functions which
    # land in open types: which names they get from whoever calls them and
    # which stored open types those names go to.
    def check_open_functions
      per_call =
        open_values.select { |(_, origin)| call_slot(origin) }

      groups =
        per_call.group_by(&.[1])

      groups.each do |origin, items|
        @slot_uses[origin] =
          items.compact_map do |(node, _)|
            if callee?(node)
              {node, surroundings(node)[1], nil.as(Ast::Node?)}
            elsif land = use_landing(node)
              target = land[0]

              if target.nil? || call_slot(target)
                {node, surroundings(node)[1], target}
              end
            end
          end
      end

      loop do
        changed = false

        groups.each do |origin, items|
          guaranteed = nil.as(Set(String)?)
          sinks = Set(Ast::Node).new

          items.each do |(node, _)|
            given =
              if callee?(node)
                available_names(node)
              elsif land = use_landing(node)
                if target = land[0]
                  if call_slot(target)
                    sinks.concat(@sinks[target]? || Set(Ast::Node).new)
                    union(@guaranteed.fetch(target, nil), available_names(node))
                  else
                    # Stored: whoever calls it gives the listed values (or
                    # every value).
                    sinks.add(target)
                    listed_names(target)
                  end
                else
                  # It's closed where it lands.
                  available_names(node)
                end
              end

            guaranteed = intersect(guaranteed, given)
          end

          if !@guaranteed.has_key?(origin) ||
             @guaranteed[origin] != guaranteed ||
             @sinks[origin]? != sinks
            @guaranteed[origin] = guaranteed
            @sinks[origin] = sinks
            changed = true
          end
        end

        break unless changed
      end

      ast.nodes.select(Ast::InlineFunction).each do |function|
        next unless cache.has_key?(function)
        next unless (land = landing(function)) && (origin = land[0])

        @open_landings[function] = origin if call_slot(origin)

        @open_functions[function] =
          if call_slot(origin)
            {@guaranteed.fetch(origin, nil), @sinks[origin]? || Set(Ast::Node).new}
          else
            {listed_names(origin), Set{origin}}
          end
      end
    end

    # The values functions passed to open parameters get from the function
    # (or component) are given where it calls them: provided there (they must
    # have the type the passed functions need them as) or given by whoever
    # calls the open function the call is in. Returns whether something
    # changed (a value an open function gets from whoever calls it).
    def check_open_provided(requirements : Requirements, used : Set(Tuple(Ast::Node, String))) : Bool
      changed = false

      @cut_needs.to_a.each do |(function, name), need|
        next unless origin = @open_landings[function]?

        changed = true if check_slot_provided(
                            requirements, used, origin, name, need, Set(Ast::Node).new)
      end

      changed
    end

    def check_slot_provided(requirements, used, origin, name, need, seen) : Bool
      return false unless seen.add?(origin)

      changed = false

      @slot_uses[origin]?.try(&.each do |(reference, layers, target)|
        # Passed on: the function it's passed to gives it (if it does).
        if target && @guaranteed.fetch(target, nil).try(&.includes?(name)) != false
          changed = true if check_slot_provided(requirements, used, target, name, need, seen)
          next
        end

        layer, function =
          giving_layer(reference, layers, name)

        if layer
          check_provided(requirements, layer, name, need)
          used.add({layer[0], name})
        elsif function
          changed = true if cut_need(requirements, function, name, need)
        end
      end)

      changed
    end

    # The provided values which reach a call of an open function, or a place
    # where one is closed: they are given to whatever lands in its type, which
    # may be nothing in this program (a library can't know what its users put
    # there), so they count as read. An open type which lists its needs only
    # takes those, and an open function the call is in cuts the values around
    # it off (they come from whoever calls it).
    def open_supplied : Set(Tuple(Ast::Node, String))
      open_values.each_with_object(Set(Tuple(Ast::Node, String)).new) do |(node, origin), memo|
        unless callee?(node)
          next unless land = use_landing(node)
          next unless land[0].nil?
        end

        listed =
          listed_names(origin)

        layers =
          surroundings(node)[1]

        layers.flat_map(&.[1].keys).uniq!.each do |name|
          next if listed && !listed.includes?(name)
          next unless layer = giving_layer(node, layers, name)[0]

          memo.add({layer[0], name}) if layer[0].is_a?(Ast::Provide)
        end
      end
    end

    # The references to the needs of stored open types: calling a stored
    # function, or passing it where it's closed, needs every value it needs;
    # passing it to an open parameter needs the values the function doesn't
    # give and storing it again passes its needs on (the listed ones only, if
    # the type lists them: it needs the others where it lands).
    def open_edges : Array(Edge)
      edges = [] of Edge

      open_values.each do |(node, origin)|
        next if call_slot(origin)

        unit, layers =
          surroundings(node)

        if callee?(node)
          edges << Edge.new(from: unit, to: origin, reference: node, layers: layers)
        elsif land = use_landing(node)
          if target = land[0]
            if call_slot(target)
              next unless skip = @guaranteed.fetch(target, nil)
              edges << Edge.new(from: unit, to: origin, reference: node, layers: layers, skip: skip)
            elsif target != origin
              listed = listed_names(target)

              edges << Edge.new(from: target, to: origin, reference: node,
                layers: [] of Layer, cuts: false, only: listed)

              @listed_landings << {node, origin, target} if listed
            end
          else
            edges << Edge.new(from: unit, to: origin, reference: node, layers: layers)
          end
        end
      end

      edges
    end

    # Records what the compiler needs: the names open anonymous functions get
    # from whoever calls them, the values calls of open functions give and the
    # open functions which are closed (or partly given) where they land.
    def check_open_artifacts(requirements : Requirements)
      needs =
        ->(origin : Ast::Node) do
          requirements[origin]?.try(&.keys.sort!) || [] of String
        end

      @open_functions.each_key do |function|
        artifacts.open_functions[function] =
          (@cut_names[function]? || Set(String).new).to_a.sort!
      end

      calls.each do |call|
        next unless cache.has_key?(call)
        next unless origin = open_origin(call.expression)

        artifacts.open_calls[call] =
          if call_slot(origin)
            given_names(call.expression)
          else
            needs.call(origin)
          end
      end

      open_values.each do |(node, origin)|
        next unless land = use_landing(node)
        next unless arity = function_arity(node)

        names, open =
          if target = land[0]
            # Stored where the type lists what its callers give: it can only
            # need those (see `check_listed_landings`).
            next if listed_names(target)

            # Passed to an open parameter: it gets the values the function
            # doesn't give from here (stored again, it gets nothing here).
            next unless call_slot(target)
            next unless given = @guaranteed.fetch(target, nil)

            if call_slot(origin)
              next unless own = @guaranteed.fetch(origin, nil)
              {(own - given).to_a.sort!, true}
            else
              {needs.call(origin).reject { |name| given.includes?(name) }, true}
            end
          elsif call_slot(origin)
            {given_names(node), false}
          else
            {needs.call(origin), false}
          end

        next if names.empty?

        artifacts.wrappers[node] = {names, open, arity}
      end
    end

    # An open function stored where the type lists what its callers give
    # can only need those values.
    def check_listed_landings(requirements : Requirements)
      @listed_landings.each do |(node, origin, target)|
        next unless listed = listed_names(target)
        next unless needs = requirements[origin]?
        next unless name = needs.keys.sort!.find { |item| !listed.includes?(item) }

        not_listed(name, Need.new(needs[name].type, {node, origin}),
          requirements, target, node)
      end
    end

    # Returns the number of arguments of a function value.
    def function_arity(node : Ast::Node) : Int32?
      case type = cache[node]?.try { |item| Comparer.prune(item) }
      when Type
        type.parameters.size - 1 if type.name == "Function"
      end
    end
  end
end
