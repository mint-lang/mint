module Mint
  class Ast
    class Type < Node
      getter parameters, name, open, needs

      # An open function type (`Function(Html) with *`): whoever calls a
      # function of the type gives it the values it needs. The needs can be
      # listed (`Function(Html) with { item : String }`): then whoever calls
      # it gives exactly those and the functions get the rest where they land.
      def initialize(@parameters : Array(Node),
                     @needs : Array(WithItem)?,
                     @open : Bool,
                     @from : Parser::Location,
                     @to : Parser::Location,
                     @file : Parser::File,
                     @name : Id)
      end
    end
  end
end
