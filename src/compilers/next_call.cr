module Mint
  class Compiler
    def compile(node : Ast::NextCall) : Compiled
      compile node do
        entity =
          lookups[node]?.try(&.first?)

        if node.data.fields.empty?
          js.null
        else
          fields =
            node.data.fields.compact_map do |item|
              next unless key = item.key

              field =
                case entity
                when Ast::Component, Ast::Store, Ast::Provider
                  entity.states.find(&.name.value.==(key.value))
                end

              next unless field

              {field, compile(item.value)}
            end

          if fields.size > 1
            # Every value is computed before any state is set, so a field
            # that reads another state gets its value from before the
            # `next`, as in a record update.
            variables =
              fields.map { Variable.new }

            values =
              js.constants(
                fields.map_with_index do |(_, value), index|
                  js.assign(variables[index], value)
                end)

            assigns =
              fields.map_with_index do |(field, _), index|
                js.assign(Signal.new(field), [variables[index]] of Item)
              end

            js.call(Builtin::Batch, [
              js.arrow_function { js.statements([values] + assigns) },
            ])
          else
            js.iif { js.assign(Signal.new(fields[0][0]), fields[0][1]) }
          end
        end
      end
    end
  end
end
