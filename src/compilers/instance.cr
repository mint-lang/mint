module Mint
  class Compiler
    # The members of a component which is not global are made once for each
    # instance of it and read the values of the instance through it: the
    # instance is an object which holds them (the functions and gets of the
    # component, its states, constants and refs, and a cell for each of its
    # properties and of the values provided to it, see `cell` in the runtime).
    # The component writes the cells at the start of each of its renders.
    #
    # So a function of the component behaves the same whichever render made
    # the closure which leads to it, and a closure made in a render of it
    # depends only on what it captures (see `closure`): two of the same code
    # and captures compare equal, and a child of the component doesn't render
    # again for a new one. A child which reads a cell of the instance while it
    # renders does render again when the cell changes.
    #
    # This changes what a function of a component sees: the values of the
    # instance as they are when it reads them, not as they were when the
    # closure was made (so after an `await`, the ones of then).
    #
    # A component whose functions or gets are accessed through a reference to
    # it (`ref.function`) has no instance: a value provided around such an
    # access takes precedence over the one of the component there.
    record Instance, component : Ast::Component, object : Variable

    # The instance of the component being compiled, if any.
    @instance : Instance?

    @referenced : Set(Ast::Component)?

    # The components whose functions or gets are accessed through a reference.
    def referenced : Set(Ast::Component)
      @referenced ||= lookups.each_with_object(Set(Ast::Component).new) do |(node, (entity, component)), memo|
        next unless node.is_a?(Ast::Variable)
        next unless (access = node.parent).is_a?(Ast::Access)
        next unless access.field.same?(node)
        next unless component.is_a?(Ast::Component)

        memo.add component if entity.is_a?(Ast::Function) || entity.is_a?(Ast::Get)
      end
    end

    # Whether the component has an instance.
    def instanced?(node : Ast::Component) : Bool
      !node.global? && !referenced.includes?(node)
    end

    # The instance a node is a member of (a function, get, state, constant of
    # the component being compiled, or the component itself), if any.
    def instance_of(node : Ast::Node) : Instance?
      @instance.try do |instance|
        parent = node.parent

        instance if (parent && parent.same?(instance.component)) || node.same?(instance.component)
      end
    end

    # Rewrites the references to the values of the instance in the compiled
    # code of a member of the component (or of the component itself): they are
    # read through the instance. Other code is left as it is.
    def through_instance(node : Ast::Node, items : Compiled) : Compiled
      instance = instance_of(node) || return items

      component = instance.component
      object = instance.object

      items.each_with_object([] of Item) do |item, memo|
        if item.is_a?(Member) || item.is_a?(Tag) || item.is_a?(Asset) || item.is_a?(Deferred)
          memo << item
        elsif item.is_a?(Function)
          memo << Function.new(through_instance(node, item.value))
        elsif item.is_a?(Indent)
          memo << Indent.new(through_instance(node, item.items))
        elsif item.is_a?(SourceMapped)
          memo << SourceMapped.new(value: through_instance(node, item.value), node: item.node)
        elsif item.is_a?(Ast::Property)
          if (parent = item.parent) && parent.same?(component)
            memo << Member.new(object, item, value: true)
          else
            memo << item
          end
        elsif item.is_a?(HiddenProp)
          if item.component.same?(component)
            memo << Member.new(object, item, value: true)
          else
            memo << item
          end
        elsif item.is_a?(Signal)
          if member = instance_member(item.value, component)
            memo << Member.new(object, member, value: true)
          else
            memo << item
          end
        elsif item.is_a?(Ast::Variable)
          # A ref is given as it is (to the `ref` attribute).
          if component.refs.any? { |(ref, _)| ref.same?(item) }
            memo << Member.new(object, item)
          else
            memo << item
          end
        elsif item.is_a?(Ast::Function) || item.is_a?(Ast::Get) || item.is_a?(Ast::Style)
          if (parent = item.parent) && parent.same?(component)
            memo << Member.new(object, item)
          else
            memo << item
          end
        else
          memo << item
        end
      end
    end

    # The values of the instance of a component by name, as its members read
    # them: its properties, the values provided to it, its states, constants,
    # refs, functions and gets.
    def instance_members(instance : Instance) : Hash(String, Compiled)
      component = instance.component
      object = instance.object
      result = {} of String => Compiled

      component.properties.each do |property|
        result[property.name.value] = [Member.new(object, property, value: true)] of Item
      end

      component_values(component).each_value do |value|
        case member = value.first
        when HiddenProp
          result[member.name] = [Member.new(object, member, value: true)] of Item
        end
      end

      component.states.each do |state|
        result[state.name.value] = [Member.new(object, state, value: true)] of Item
      end

      component.constants.each do |constant|
        result[constant.name.value] = [Member.new(object, constant, value: true)] of Item
      end

      component.refs.each do |(ref, _)|
        result[ref.value] = [Member.new(object, ref, value: true)] of Item
      end

      component.functions.each do |function|
        result[function.name.value] = [Member.new(object, function)] of Item
      end

      component.gets.each do |get|
        result[get.name.value] = [Member.new(object, get)] of Item
      end

      result
    end

    # Returns the node of a signal which is a value of the instance of the
    # component (a state, a constant or a ref of it, or the size of one of its
    # elements), if it is one.
    private def instance_member(value : Ast::Node | Size, component : Ast::Component) : (Ast::Node | Size)?
      case value
      when Size
        value
      when Ast::Variable
        # A ref of the component.
        value if component.refs.any? { |(name, _)| name.same?(value) }
      when Ast::State, Ast::Constant
        parent = value.parent
        value if parent && parent.same?(component)
      end
    end
  end
end
