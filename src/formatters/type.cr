module Mint
  class Formatter
    def format(node : Ast::Type) : Nodes
      parameters =
        format_arguments node.parameters, empty_parenthesis: false

      name =
        format node.name

      if needs = node.needs
        name + parameters + [" with "] + group(
          items: needs.map(&->format(Ast::Node)),
          behavior: Behavior::BreakAll,
          ends: {"{", "}"},
          separator: ",",
          pad: true)
      elsif node.open
        name + parameters + [" with *"]
      else
        name + parameters
      end
    end
  end
end
