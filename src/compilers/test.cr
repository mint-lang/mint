module Mint
  class Compiler
    def compile(node : Ast::Test) : Compiled
      # A test is an entry point: the values it needs which nothing provides
      # are their default values.
      compile node do
        with_values(@values.merge(default_values(node))) { compile_test(node) }
      end
    end

    def compile_test(node : Ast::Test) : Compiled
      location =
        [
          Raw.new({
            start:    {node.from.line, node.from.column},
            end:      {node.to.line, node.to.column},
            filename: node.file.relative_path_posix,
          }.to_json),
        ]

      name =
        compile node.name

      refs =
        js.constants(node.refs.to_h.keys.map do |ref|
          {
            node, ref,
            js.call(Builtin::Signal, [js.new(nothing, [] of Compiled)]),
          }.as(Tuple(Ast::Node, Ast::Node, Compiled))
        end)

      expression =
        case operation = node.expression
        when Ast::Operation
          if (operator = operation.operator).in?("==", "!=")
            right =
              compile operation.right

            left =
              compile operation.left

            js.call(
              Builtin::TestOperation,
              [left, right, [operator] of (Item)])
          end
        end || compile(node.expression)

      js.object({
        "proc"     => js.arrow_function { js.statements([refs, js.return(expression)]) },
        "location" => location,
        "name"     => name,
      })
    end
  end
end
