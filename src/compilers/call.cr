module Mint
  class Compiler
    def compile(node : Ast::Call) : Compiled
      compile node do
        # Functions which take values are called directly with them.
        function =
          callee(node.expression)

        @callees.add(node.expression) if function

        expression =
          compile node.expression

        captures =
          [] of Compiled

        args =
          artifacts.call_arguments[node].dup

        # An open function gets the values as its last argument.
        needs =
          artifacts.open_calls[node]?

        if needs
          # The last one is the place of the return type.
          args.pop
        else
          while args.size > 0 && args.last.nil?
            args.pop
          end
        end

        arguments =
          args.map do |item|
            next ["undefined"] unless item

            case item.value
            when Ast::Discard
              [Variable.new.as(Item)].tap { |var| captures << var }
            else
              compile item
            end
          end

        receiver =
          case
          when node.expression.is_a?(Ast::InlineFunction)
            ["("] + expression + [")"]
          else
            expression
          end

        arguments << needs_object(needs) if needs

        call =
          js.call(receiver, (function ? hidden_arguments(function) : [] of Compiled) + arguments)

        if captures.size > 0
          ["("] + js.arrow_function(captures) { js.return(call) } + [")"]
        else
          call
        end
      end
    end
  end
end
