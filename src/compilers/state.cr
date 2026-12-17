module Mint
  class Compiler
    def resolve(node : Ast::State)
      resolve node do
        default =
          through_instance(node, compile(node.default))

        method =
          if (parent = node.parent).is_a?(Ast::Component) && !parent.global?
            Builtin::UseSignal
          else
            Builtin::Signal
          end

        {node, node, js.call(method, [default])}
      end
    end
  end
end
