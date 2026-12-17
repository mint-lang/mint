module Mint
  class Formatter
    def format(node : Ast::With) : Nodes
      ["with "] + format(node.items, ", ") + [" "] + format(node.body)
    end

    def format(node : Ast::WithItem) : Nodes
      head =
        format(node.name) + [" : "] + format(node.type)

      item =
        if default = node.default
          break_not_fits(
            items: {head, format(default)},
            separator: " =")
        else
          head
        end

      # A member of a component has its own keyword.
      if node.parent.is_a?(Ast::Component)
        ["with "] + item
      else
        item
      end
    end
  end
end
