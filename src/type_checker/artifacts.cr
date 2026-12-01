module Mint
  class TypeChecker
    class Artifacts
      getter ast, lookups, cache, checked, record_field_lookup, assets
      getter types, variables, component_records, resolve_order, locales
      getter scope, components_touched, references, async, exported
      getter call_arguments, requirements, slots, shortcuts, requirement_items, overrides, dependencies
      getter defaults, landings, open_functions, open_calls, wrappers

      def initialize(@ast : Ast,
                     @component_records = {} of String => {Ast::Component, Record},
                     @call_arguments = {} of Ast::Node => Array(Ast::Field?),
                     @components_touched = Set(Ast::Component).new,
                     @record_field_lookup = {} of Ast::Node => String,
                     @variables = {} of Ast::Node => Tuple(Ast::Node, Ast::Node),
                     @lookups = {} of Ast::Node => Tuple(Ast::Node, Ast::Node?),
                     @assets = [] of Ast::Directives::Asset,
                     @cache = {} of Ast::Node => Checkable,
                     @locales = {} of String => Hash(String, Ast::Field),
                     @resolve_order = [] of Ast::Node,
                     @async = Set(Ast::Node).new,
                     @checked = Set(Ast::Node).new,
                     @exported = Set(Ast::Node).new,
                     @requirements = {} of Ast::Node => Array(String),
                     @slots = {} of Ast::Property => Array(String),
                     @shortcuts = Set(Ast::Node).new,
                     @requirement_items = {} of Ast::Node => Hash(String, Ast::WithItem),
                     @overrides = {} of Ast::Node => Set(String),
                     @dependencies = {} of Ast::Node => Array(String),
                     @defaults = {} of Ast::Node => Hash(String, Ast::WithItem),
                     @landings = {} of Ast::Node => Checkable?,
                     @open_functions = {} of Ast::Node => Array(String),
                     @open_calls = {} of Ast::Node => Array(String),
                     @wrappers = {} of Ast::Node => Tuple(Array(String), Bool, Int32))
        @scope = Scope.new(@ast)
        @references = ReferencesTracker.new
      end
    end
  end
end
