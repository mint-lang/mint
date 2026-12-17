module Mint
  class Compiler
    def compile(node : Ast::Defer) : Compiled
      compile node do
        # Deferred code runs on its own so only the default values of what
        # it needs are in scope.
        body =
          with_values(default_values(node)) do
            with_cut({} of String => Compiled) { compile(node.body) }
          end

        add(node, node, body)

        [Deferred.new(node)] of Item
      end
    end
  end
end
