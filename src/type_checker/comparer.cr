module Mint
  class TypeChecker
    module Comparer
      extend self

      def matches_any?(node, targets)
        targets.any? { |target| compare(node, target) }
      end

      def compare_as_promises(node1, node2, *, first_only : Bool = false)
        promise = false

        if node1.name != node2.name &&
           ((node1.name == "Promise" && node1.parameters.size == 1) ||
           (node2.name == "Promise" && node2.parameters.size == 1 && !first_only))
          node1 =
            node1.parameters.first if node1.name == "Promise"

          node2 =
            node2.parameters.first if node2.name == "Promise" && !first_only

          promise = true
        end

        compare(node1, node2).try do |resolved|
          if promise
            Type.new("Promise", [resolved] of Checkable)
          else
            resolved
          end
        end
      end

      def compare(node1, node2, *, expand : Bool = false)
        prune(unify(fresh(prune(node1)), fresh(prune(node2)), expand: expand))
      rescue
        nil
      end

      def fill(node, mapping : Hash(String, Checkable))
        node = prune(node)

        case node
        when Variable
          mapping[node.name]? || node
        when Type
          parameters =
            node.parameters.map { |param| fill(param, mapping).as(Checkable) }

          variants =
            node.variants.compact_map do |variant|
              case item = fill(variant, mapping).as(Checkable)
              when Type
                item
              end
            end

          Type.new(node.name, parameters, node.label, variants, node.origin, node.needs)
        else
          node
        end
      end

      def dbg(node : Checkable)
        case node
        when Variable
          if i = node.instance
            "#{node.name}:#{node.id} -> #{dbg(i)}"
          else
            "#{node.name}:#{node.id}"
          end
        when Type
          variants =
            unless node.variants.empty?
              node.variants.map(&->dbg(Checkable)).join(" | ")
            end

          base =
            if node.parameters.empty?
              node.name
            else
              "#{node.name}(#{node.parameters.map(&->dbg(Checkable)).join(", ")})"
            end

          if variants
            "#{base}<#{variants}>"
          else
            base
          end
        else
          node.to_s
        end
      end

      def unify(node1, node2, *, expand : Bool)
        node1 = prune(node1)
        node2 = prune(node2)

        # puts "#{dbg(node1)} <> #{dbg(node2)}"
        case
        when node1.is_a?(Variable)
          unless node1 == node2
            if occurs_in_type(node1, node2)
              raise "Recursive unification!"
            end
            node1.instance = node2
          end
          node1
        when node2.is_a?(Variable)
          unify(node2, node1, expand: expand)
        when node1.is_a?(Record) && node2.is_a?(Type)
          raise "Not unified!" unless node1.name == node2.name
          node1
        when node2.is_a?(Record) && node1.is_a?(Type)
          unify(node2, node1, expand: expand)
        when node1.is_a?(Record) && node2.is_a?(Record)
          raise "Not unified!" unless node1.fields.size == node2.fields.size
          node1.fields.each do |key, type|
            raise "Not unified!" unless node2.fields[key]?
            unify(type, node2.fields[key], expand: expand)
          end
          node1
        when node1.is_a?(Type) && node2.is_a?(Type)
          if node1.name != node2.name
            if node1.variants.size > 0 && node2.variants.size == 0 && expand
              if variant = node1.variants.find(&.name.==(node2.name))
                unify(variant, node2, expand: expand)
              else
                raise "Can't unify #{node1} with #{node2} no variant matches!"
              end
            else
              raise "Can't unify #{node1} with #{node2}!"
            end
          elsif node1.parameters.size != node2.parameters.size
            raise "Can't unify #{node1} with #{node2} parameter size mismatch!"
          else
            node1.parameters.each_with_index do |item, index|
              unify(item, node2.parameters[index], expand: expand)
            end
          end

          # An open function type stays open when it meets a closed one.
          unless node1.origin
            node1.origin = node2.origin
            node1.needs = node2.needs
          end
          node1
        else
          raise "Not unified!"
        end
      end

      def occurs_in_type(node1, node2)
        node2 = prune(node2)

        case
        when node1 == node2
          true
        when node2.is_a?(Type)
          occurs_in_type_array(node1, node2.parameters)
        else
          false
        end
      end

      def occurs_in_type_array(node, parameters)
        parameters.any? { |type| occurs_in_type node, type }
      end

      def normalize(type : Type, mapping = {} of String => Variable)
        type.variants.map! do |variant|
          normalize(variant, mapping)
        end

        type.parameters.map! do |parameter|
          case parameter
          when Variable
            mapping[parameter.name]? || (mapping[parameter.name] = parameter)
          when Type
            normalize(parameter, mapping)
          else
            parameter
          end.as(Checkable)
        end

        type
      end

      def normalize(node : Record)
        node
      end

      def normalize(node : Variable)
        node
      end

      def fresh(node : Variable)
        Variable.new(node.name, node.label)
      end

      def fresh(node : Type, mapping = {} of Int32 => Variable)
        params =
          node
            .parameters
            .map do |parameter|
              case parameter
              when Variable
                mapping[parameter.id]? || (mapping[parameter.id] = fresh(parameter)).as(Checkable)
              when Type
                fresh(parameter, mapping).as(Checkable)
              else
                fresh(parameter).as(Checkable)
              end
            end

        variants =
          node.variants.compact_map do |variant|
            case item = fresh(variant, mapping).as(Checkable)
            when Type
              item
            end
          end

        Type.new(node.name, params, node.label, variants, node.origin, node.needs)
      end

      def fresh(node : Record)
        fields =
          node
            .fields
            .each_with_object({} of String => Checkable) do |(key, value), memo|
              memo[key] = fresh value
            end

        Record.new(node.name, fields, node.mappings, label: node.label)
      end

      def prune(node : Variable)
        node.instance.try do |instance|
          prune(instance).tap(&.label=(node.label))
        end || node
      end

      def prune(node : Type)
        node.parameters.map! { |param| prune(param).as(Checkable) }
        node
      end

      def prune(node : Record)
        node
      end
    end
  end
end
