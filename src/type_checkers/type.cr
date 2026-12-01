module Mint
  class TypeChecker
    def check(node : Ast::Type) : Checkable
      parameters =
        resolve node.parameters

      if definition = ast.type_definitions.find(&.name.value.==(node.name.value))
        mapping =
          definition.parameters.map_with_index do |param, index|
            {param.value, parameters[index]}
          end.to_h

        Comparer.fill(resolve(definition), mapping).dup
      else
        component_records[node.name.value]?.try(&.last) ||
          Comparer.normalize(Type.new(node.name.value, parameters,
            origin: (node if node.open), needs: open_needs(node)))
      end
    end

    # Returns the types of the listed needs of an open function type.
    def open_needs(node : Ast::Type) : Hash(String, Checkable)?
      node.needs.try do |items|
        check_names(items, "open function type")

        items.to_h { |item| {item.name.value, resolve(item)} }
      end
    end
  end
end
