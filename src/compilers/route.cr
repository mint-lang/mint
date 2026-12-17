module Mint
  class Compiler
    def compile(node : Ast::Route) : Compiled
      compile node do
        # A route is an entry point: the values it needs are their default
        # values.
        expression =
          with_values(default_values(node)) do
            with_cut({} of String => Compiled) { compile node.expression }
          end

        arguments =
          compile node.arguments

        mapping =
          node
            .arguments
            .map { |argument| js.string(argument.name.value) }

        decoders =
          node
            .arguments
            .map { |argument| decoder(cache[argument]) }

        handler =
          js.arrow_function(arguments) { js.return(expression) }

        js.object({
          "await"    => [node.await.to_s] of Item,
          "path"     => js.string(node.url),
          "decoders" => js.array(decoders),
          "mapping"  => js.array(mapping),
          "handler"  => handler,
        })
      end
    end
  end
end
