module Mint
  class Compiler
    def compile(node : Ast::InlineFunction) : Compiled
      compile node do
        mark = Variable.count

        # An open function gets values from whoever calls it as its last
        # argument.
        needs =
          artifacts.open_functions[node]?.try do |names|
            {Variable.new, names}
          end

        cut =
          if needs
            @cut.merge(needs[1].to_h { |name| {name, [needs[0], ".#{name}"] of Item} })
          else
            @cut
          end

        body =
          with_cut(cut) do
            case item = node.body
            when Ast::Block
              compile item, for_function: true
            else
              compile item
            end
          end

        arguments =
          compile node.arguments

        arguments << [needs[0]] of Item if needs

        own =
          node.arguments.each_with_object([] of Variable | Ast::Node) do |argument, memo|
            memo << argument
          end

        own << needs[0] if needs

        closure(node, node, mark, own, arguments) { body }
      end
    end
  end
end
