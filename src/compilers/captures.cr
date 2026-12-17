module Mint
  class Compiler
    # The closures the compiler makes in a component which has an instance
    # (see `Instance`) for the functions in its source, and the wrappers it
    # makes around them, are tagged with what they capture, so two of the same
    # code and equal captured values compare equal (see `capture` in the
    # runtime): a child doesn't render again for a new one.
    #
    # What a closure captures are the local bindings it uses from around it:
    # the arguments of the functions around it, their `let`s, their `for` and
    # pattern variables, the values of a `provide` around it, the values given
    # to an open function it's in and the object of the instance it reads the
    # component's values through (so closures of different instances never
    # compare equal). What is top-level is the same in every render: it's not
    # captured.

    # The id of every closure by the node (or other key) of its place.
    @closure_ids = {} of Ast::Node | String => Int32

    # Whether the default of a property is being compiled (see `closure`).
    @in_default = false

    # Whether the node is within the other one (in the same file).
    def inside?(node : Ast::Node, other : Ast::Node) : Bool
      node.file.same?(other.file) &&
        other.from.offset <= node.from.offset &&
        node.to.offset <= other.to.offset
    end

    # Compiles a closure which is used as a value: the arrow function of the
    # given arguments and the block. In a component which has an instance it's
    # tagged with its id and its captures. `mark` is the number of the last
    # variable made before the block was compiled: the variables made after it
    # are declared in the closure. So are the declarations within `within`
    # (the node of the function in the source, if any), and `own`.
    def closure(
      key : Ast::Node | String,
      within : Ast::Node?,
      mark : Int32,
      own : Array(Variable | Ast::Node) = [] of Variable | Ast::Node,
      arguments : Array(Compiled) = [] of Compiled,
      &
    ) : Compiled
      arrow = js.arrow_function(arguments) { yield }

      return arrow unless instance = @instance

      # The values of the instance (properties, states, functions...) are
      # only read through its object once the code of the member is
      # rewritten (see `through_instance`), which happens after its closures
      # are made: so what is scanned is the closure rewritten the same way,
      # where they are reads of the object.
      found = [] of Variable | Ast::Node
      locals(through_instance(instance.component, arrow), found)

      captures =
        found.reject do |item|
          next true if own.includes?(item)

          case item
          when Variable
            # Made in the closure (or in one within it).
            item.number > mark
          when Ast::Argument
            # Declared in the closure if it's an argument of a function in it.
            within.try { |node| inside?(item, node) }
          when Ast::Variable
            # Declared in the closure if what it refers to is.
            declaration = variables[item]?.try(&.[0]) || item
            within.try { |node| inside?(declaration, node) }
          else
            false
          end
        end

      # A property default is evaluated in the parameters, where the
      # instance doesn't exist yet and the other properties are plain
      # bindings: a closure in it which captures anything is not tagged, so
      # a new one is always a change. (One which captures nothing is the same
      # in every render.)
      return arrow if @in_default && !captures.empty?

      id = @closure_ids[key] ||= @closure_ids.size + 1

      tag =
        if captures.empty?
          [id.to_s] of Item
        else
          values = ([] of Compiled) << ([id.to_s] of Item)
          captures.each { |item| values << Array(Item).new(1, item) }
          js.array(values)
        end

      js.call([Builtin::Capture] of Item, [tag, arrow])
    end

    # Collects the identifiers of the local bindings in the compiled code, in
    # the order of their first use: the variables the compiler made, the
    # arguments of functions and the targets of `let`s and `for`s. (What a
    # member of an instance is read through is one item of its own.)
    private def locals(items : Compiled, into : Array(Variable | Ast::Node)) : Nil
      items.each do |item|
        if item.is_a?(Variable) || item.is_a?(Ast::Argument) || item.is_a?(Ast::Variable)
          into << item unless into.includes?(item)
        elsif item.is_a?(Member)
          # What it reads through: the object of the instance.
          into << item.instance unless into.includes?(item.instance)
        elsif item.is_a?(Function)
          locals(item.value, into)
        elsif item.is_a?(SourceMapped)
          locals(item.value, into)
        elsif item.is_a?(Indent)
          locals(item.items, into)
        end
      end
    end
  end
end
