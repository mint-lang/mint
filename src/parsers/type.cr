module Mint
  class Parser
    def type : Ast::Type?
      parse do |start_position|
        next unless name = id

        if char! '('
          parameters = list(separator: ',', terminator: ')') do
            whitespace
            type = self.type || type_variable

            whitespace
            next error :type_expected_type_or_type_variable do
              expected "a type or a type variable", word
              snippet self
            end unless type

            type
          end

          next error :type_expected_closing_parenthesis do
            expected "the closing parenthesis of a type", word
            snippet self
          end unless char! ')'
        else
          parameters = [] of Ast::Type | Ast::TypeVariable
        end

        open, needs =
          if name.value == "Function"
            open_marker
          else
            {false, nil}
          end

        Ast::Type.new(
          parameters: parameters,
          needs: needs,
          open: open,
          from: start_position,
          to: position,
          file: file,
          name: name)
      end
    end

    # The marker of an open function type: `with *` (whoever calls a
    # function of the type gives it the values it needs) or the needs listed
    # (`with { item : String }`).
    def open_marker : Tuple(Bool, Array(Ast::WithItem)?)
      parse(track: false) do
        whitespace
        next unless keyword! "with"
        whitespace

        if char! '*'
          {true, nil}
        elsif char! '{'
          whitespace

          needs =
            list(terminator: '}', separator: ',') { with_item(default: false) }

          whitespace

          next error :type_expected_need do
            expected "the name of a value an open function needs", word
            snippet self
          end if needs.empty?

          next error :type_expected_needs_closing_bracket do
            expected "the closing bracket of the needs of an open function", word
            snippet self
          end unless char! '}'

          {true, needs}
        end
      end || {false, nil}
    end
  end
end
