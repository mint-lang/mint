module Mint
  # It returns a unique identifier for a given item of a given base item.
  #
  # In Mint it's used to generate JavaScript variable names as well as names
  # for blocks of selectors and CSS properties.
  class NamePool(T, B)
    # ECMAScript keywords, literals, strict-mode future reserved words, and
    # strict-mode restricted binding identifiers (`eval`, `arguments`).
    RESERVED = %w[
      arguments await break case catch class const continue debugger default
      delete do else enum eval export extends false finally for function if
      implements import in instanceof interface let new null package private
      protected public return static super switch this throw true try typeof
      var void while with yield
    ].to_set

    @cache = {} of Tuple(B, T) => String
    @current = {} of B => String

    def initialize(@initial = 'a'.pred.to_s)
    end

    def of(subject : T, base : B)
      @cache[{base, subject}] ||= next_name(subject, base)
    end

    def next_name(subject : T, base : B)
      loop do
        name = @current[base] = (@current[base]? || @initial).succ
        return name unless RESERVED.includes?(name)
      end
    end
  end
end
