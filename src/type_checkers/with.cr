module Mint
  class TypeChecker
    def check(node : Ast::WithItem) : Checkable
      type =
        resolve node.type

      error! :with_type_variable do
        snippet "The type of a value cannot have type variables:", type
        snippet "The value in question is here:", node
      end if type.have_holes?

      node.default.try do |item|
        default =
          resolve item

        error! :with_default_type_mismatch do
          block "The type of the default value of a value does not match " \
                "its type."

          expected type, default
          snippet "The value in question is here:", node
        end unless Comparer.compare(type, default, expand: true)

        check_with_default(node, item)
      end

      type
    end

    def check(node : Ast::With) : Checkable
      resolve node.items
      resolve node.body
    end

    # The default of a value is used where nothing provides the value (at
    # the top of the application), so it can only use what is available
    # everywhere: the constants, functions and types of modules, stores and
    # providers (and what it defines itself, the arguments of an anonymous
    # function for example).
    def check_with_default(node : Ast::WithItem, default : Ast::Node)
      variables.each do |reference, (entity, parent)|
        next unless inside?(reference, default)
        next if inside?(entity, default)
        next if global_entity?(entity, parent)

        error! :with_default_not_global do
          block "The default value of a value can only use the constants, " \
                "functions and types of modules, stores and providers, " \
                "because it is used where nothing provides the value."

          snippet "It uses this:", reference
          snippet "The value in question is here:", node
        end
      end
    end

    # Whether the entity is available everywhere.
    def global_entity?(entity : Ast::Node, parent : Ast::Node) : Bool
      case entity
      when Ast::TypeDefinition,
           Ast::TypeVariant,
           Ast::Provider,
           Ast::Module,
           Ast::Store
        true
      else
        parent.is_a?(Ast::TypeDefinition) ||
          parent.is_a?(Ast::Provider) ||
          parent.is_a?(Ast::Module) ||
          parent.is_a?(Ast::Store)
      end
    end

    # Returns the item whose default value the node is in, if any.
    def with_default_of(node : Ast::Node) : Ast::WithItem?
      current = node

      while parent = current.parent
        return parent if parent.is_a?(Ast::WithItem) && parent.default == current
        current = parent
      end
    end
  end
end
