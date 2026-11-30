module Mint
  class TypeChecker
    class Type
      getter parameters : Array(Checkable)
      getter variants : Array(Type)
      getter name : String

      property optional_count : Int32 = 0
      property label : String?

      # Where an open function type (`Function(Html) with *`) is written: the
      # values its functions need are given by whoever calls them.
      property origin : Ast::Node?

      # The listed needs of an open function type
      # (`Function(Html) with { item : String }`), by name.
      property needs : Hash(String, Checkable)?

      def initialize(
        @name,
        @parameters = [] of Checkable,
        @label = nil,
        @variants = [] of Type,
        @origin = nil,
        @needs = nil,
      )
      end

      def to_mint
        to_s
      end

      def to_pretty
        if items = needs
          listed =
            items.map { |key, value| "#{key} : #{value.to_pretty}" }

          "#{pretty} with { #{listed.join(", ")} }"
        elsif origin
          "#{pretty} with *"
        else
          pretty
        end
      end

      private def pretty
        if parameters.empty?
          name
        else
          params =
            parameters.map do |param|
              pretty =
                param.to_pretty.as(String)

              if param.label
                "#{param.label}: #{pretty}"
              else
                pretty
              end
            end

          if params.size > 1 || params[0].includes?("\n")
            "#{name}(\n#{params.join(",\n").indent})"
          else
            "#{name}(#{params[0]})"
          end
        end
      end

      def have_holes?
        parameters.any?(&.have_holes?)
      end

      def to_s(io : IO)
        io << name
        unless parameters.empty?
          io << '('
          parameters.join(io, ", ")
          io << ')'
        end
      end
    end
  end
end
