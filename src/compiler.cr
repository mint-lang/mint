module Mint
  class Compiler
    include Errorable
    include Helpers

    # Represents a compiled item
    alias Item = Ast::Node | Builtin | String | Signal | Indent | Raw | Size |
                 Function | Await | SourceMapped | Record | HiddenProp |
                 Variable | Encoder | Decoder | Asset | Deferred | Tag |
                 Member

    # Represents an generated identifier from the parts of the union type.
    alias Id = Ast::Node | Variable | Encoder | Decoder | Record | Size | Tag

    # Represents compiled code.
    alias Compiled = Array(Item)

    # Represents entities which are used in a program.
    alias Used = Set(Ast::Node | Encoder | Decoder | Record | Builtin | Tag)

    # Represents an reference to a deferred file
    record Deferred, value : Ast::Node

    # Represents a Preact signal (https://preactjs.com/guide/v10/signals/). Signals are treated
    # differently from variables because we will need to access them using the `.value` accessor.
    record Signal, value : Ast::Node | Size

    # Represents an reference to a file
    record Asset, value : Ast::Node

    # Represents a value passed to a component as a hidden property.
    record HiddenProp, component : Ast::Component, name : String

    # A node for tracking source mappings.
    record SourceMapped, value : Compiled, node : Ast::Node

    # Represents a member of the instance of a component (see `Instance`):
    # `instance.member`, with `.value` when it's a cell or a signal.
    record Member,
      instance : Variable,
      member : Ast::Node | HiddenProp | Signal | Size,
      value : Bool = false

    # Represents a function.
    record Function, value : Compiled

    # Represents code which needs to be indented.
    record Indent, items : Compiled

    # Represents raw code (which does not get modified or indented).
    record Raw, value : String

    # Represents a size directive associated to an HTML element.
    record Size

    # Represents a variable. Each one is numbered in the order they are made.
    class Variable
      property number : Int32

      def initialize
        @number = @@count += 1
      end

      def self.count : Int32
        @@count
      end

      @@count = 0
    end

    # Represents an encoder.
    class Encoder; end

    # Represents a decoder.
    class Decoder; end

    # Represents a decoder.
    class Record; end

    # Represents the await keyword.
    class Await; end

    # Represents a tag.
    record Tag, name : String, node : Ast::Node

    enum Bundle
      Index
    end

    # Builtin functions in the runtime.
    enum Builtin
      # Pattern matching.
      PatternVariable
      PatternRecord
      PatternSpread
      PatternMany
      Destructure
      Pattern
      Match

      # Types, variants, records.
      NewVariant
      Variant
      Record

      # Rendering.
      NormalizeChildren
      CreateElement
      LazyComponent
      CreatePortal
      Fragment
      Lazy

      # Effects.
      UseDimensions
      UseDidUpdate
      UseRefSignal
      UseFunction
      UseEffect
      UseSignal
      Computed
      UseMemo
      Signal
      Batch
      Capture
      Cells
      Instance

      # Providers.
      CreateProvider
      Subscriptions
      UseId
      Uuid

      # Encoders.
      EncodeMapArray
      EncodeVariant
      EncodeTuple
      EncodeArray
      EncodeMaybe
      EncodeTime
      EncodeMap
      Encoder

      # Decoders.
      DecodeMapArray
      DecodeBoolean
      DecodeVariant
      DecodeObject
      DecodeString
      DecodeNumber
      DecodeField
      DecodeMaybe
      DecodeArray
      DecodeTuple
      DecodeTime
      DecodeType
      DecodeMap
      Decoder

      # Navigation and program.
      NavigateHash
      Navigate
      HrefHash
      Program
      Embed
      Href

      # Utilities.
      NormalizeEvent
      BracketAccess
      PromiseAll
      IsThruthy
      MapAccess
      Identity
      ToArray
      Compare
      Define
      Access
      Curry
      Load
      Or

      # Reference
      SetTestRef
      SetRef

      # Styles and CSS.
      Style

      # Test
      TestOperation
      TestContext
      TestRender
      TestRunner

      # Translations
      Translations
      Translate
      SetLocale
      Locale

      # Debugging
      Inspect
    end

    delegate resolve_order, variables, cache, lookups, checked, to: artifacts
    delegate record_field_lookup, ast, components_touched, to: artifacts
    delegate exported, to: artifacts

    # Contains the generated encoders.
    getter encoders = Hash(TypeChecker::Checkable, Compiled).new

    # Contains the generated decoders.
    getter decoders = Hash(TypeChecker::Checkable, Compiled).new

    # Contains the compiled JavaScript tree.
    getter compiled = [] of Tuple(Ast::Node, Id, Compiled)

    # A set to track already rendered nodes.
    getter touched : Set(Ast::Node) = Set(Ast::Node).new

    # Contains the generated record constructors.
    getter records = Hash(String, Compiled).new

    # A set to track size directives.
    getter sizes = Hash(Ast::Node, Size).new

    # A container for tags.
    getter tags = Hash(String, Tag).new

    # The type checker artifacts.
    getter artifacts : TypeChecker::Artifacts

    # A hash to store fallback variables.
    getter fallbacks = Hash(Ast::Node?, Variable).new

    # The style builder instance.
    getter style_builder : StyleBuilder

    # The compiler config.
    getter config : Bundler::Config

    # The JavaScript builder instance.
    getter js : Js

    def initialize(@artifacts, css_prefix, @config)
      @formatter =
        Formatter.new(config.json.formatter)

      @js =
        Js.new(optimize: config.optimize)

      @style_builder =
        StyleBuilder.new(css_prefix: css_prefix, optimize: config.optimize)
    end

    # Adds a compiled entity.
    def add(node : Ast::Node, id : Id, value : Compiled)
      compiled << {node, id, value}
    end

    # Adds multiple compiled entities.
    def add(items : Array(Tuple(Ast::Node, Id, Compiled)?))
      items.compact.each { |(node, id, compiled)| add(node, id, compiled) }
    end

    # Compiles a node. If the node is already compiled or not checked it
    # returns an empty compiled node.
    def compile(node : Ast::Node, &) : Compiled
      if touched.includes?(node) || !node.in?(artifacts.checked)
        [] of Item
      else
        ([SourceMapped.new(node: node, value: wrap_open(node, yield))] of Item).tap do
          touched.add(node)
        end
      end
    end

    # Compiles multiple nodes and joins them with the separator.
    def compile(nodes : Array(Ast::Node), separator : String) : Compiled
      compile(nodes).intersperse([separator]).flatten
    end

    # Compiles multiple nodes.
    def compile(nodes : Array(Ast::Node)) : Array(Compiled)
      nodes.map { |node| compile(node) }
    end

    # Fallback for compiling a node.
    def compile(node : Ast::Node) : Compiled
      unreachable! "Missing compiler for: #{node.class.to_s.upcase}"
    end

    # Resolves a top-level node.
    def resolve(node : Ast::Node, &)
      return unless node.in?(artifacts.checked)
      return if touched.includes?(node)
      touched.add(node)
      with_values(unit_values(node)) { with_cut({} of String => Compiled) { yield } }
    end

    # Resolves top-level nodes.
    def resolve(nodes : Array(Ast::Node))
      nodes.map { |node| resolve(node) }
    end

    # Fallback resolving nodes.
    def resolve(node : Ast::Node)
      unreachable! "Missing resolver for: #{node.class.to_s.upcase}"
    end

    # Translations
    def translations : Array(Compiled)
      mapped =
        artifacts
          .locales
          .each_with_object({} of String => Hash(String, Compiled)) do |(key, data), memo|
            data.each do |language, node|
              if node.value.in?(artifacts.checked)
                memo[language] ||= {} of String => Compiled
                memo[language]["'#{key}'"] = translation(node.value)
              end
            end
          end

      object =
        mapped.each_with_object({} of String => Compiled) do |(language, tokens), memo|
          memo[language] = js.object(tokens)
        end

      if object.empty?
        [[] of Item]
      else
        [
          js.assign([Builtin::Translations, ".value"] of Item, js.object(object)),
          js.assign([Builtin::Locale, ".value"] of Item, js.string(object.keys.first)),
        ]
      end
    end

    # Compiles the value of a translation. It's an entry point: the values
    # it needs are their default values.
    def translation(node : Ast::Node) : Compiled
      with_values(default_values(top_node(node))) do
        with_cut({} of String => Compiled) { compile(node) }
      end
    end

    def exports : Compiled
      exports =
        exported.compact_map do |node|
          case node
          when Ast::Function
            case parent = node.parent
            when Ast::Component,
                 Ast::Provider,
                 Ast::Module,
                 Ast::Store
              {"#{parent.name.value}.#{node.name.value}", exported_function(node)}
            end
          when Ast::Constant
            case parent = node.parent
            when Ast::Component,
                 Ast::Provider,
                 Ast::Module,
                 Ast::Store
              {"#{parent.name.value}.#{node.name.value}", [node] of Item}
            end
          when Ast::Component
            {
              node.name.value,
              js.call(Builtin::Embed, [[node] of Item]),
            }
          when Ast::TypeVariant
            {node.value.value, tag(node, cache[node])}
          end
        end.to_h

      exports =
        exports.transform_keys(&.gsub('.', '_'))

      if exports.empty?
        [] of Item
      else
        ["export "] + js.constants(exports)
      end
    end

    # Returns an exported function: its hidden parameters come first, so
    # JavaScript calls it through a function which leaves them `undefined`
    # (they get their default values).
    def exported_function(node : Ast::Function) : Compiled
      names =
        hidden_names(node)

      return [node] of Item if names.empty?

      rest =
        ["..."] + [Variable.new] of Item

      js.arrow_function([rest]) do
        js.return(js.call([node] of Item,
          names.map { ["undefined"] of Item } + [rest]))
      end
    end

    # Compiles the program call.
    def program : Compiled
      ast.main.try do |component|
        routes =
          compile(ast.routes.flat_map(&.routes))

        globals =
          ast
            .components
            .select(&.global?)
            .each_with_object({} of Item => Compiled) do |item, memo|
              memo[item.as(Item)] = [item] of Item
            end

        ["export default "] + js.arrow_function do
          js.call(Builtin::Program, [
            [component] of Item,
            js.object(globals),
            ok,
            js.array(routes),
            [config.hash_routing.to_s] of Item,
          ])
        end
      end || [] of Item
    end

    # Compile test runner.
    def test(*, url, id, glob) : Compiled
      subjects =
        ast.suites.select do |suite|
          File.match?(glob, Path[suite.file.path].relative_to(Dir.current))
        end

      suites =
        compile(subjects)

      globals =
        ast
          .components
          .select(&.global?)
          .each_with_object({} of Item => Compiled) do |item, memo|
            memo[item.as(Item)] = [item] of Item
          end

      ["export default "] + js.arrow_function do
        js.new(Builtin::TestRunner, [
          js.array(suites),
          js.object(globals),
          js.string(url),
          js.string(id),
        ])
      end
    end

    # Semantic tokenizes the given AST.
    def tokenize(ast : Ast) : Compiled
      mapped =
        SemanticTokenizer
          .tokenize_with_lines(ast)
          .map do |parts|
            items =
              parts.map do |item|
                case item
                in String
                  js.string(item)
                in Tuple(SemanticTokenizer::TokenType, String)
                  js.call(Builtin::CreateElement, [
                    [%("span")] of Item,
                    js.object({"className".as(Item) => [
                      %("#{item[0].to_s.underscore}"),
                    ] of Item}),
                    js.array([js.string(item[1])]),
                  ])
                end
              end

            js.call(Builtin::CreateElement, [
              [%("span")] of Item,
              js.object({"className".as(Item) => [%("line")] of Item}),
              js.array(items),
            ])
          end

      js.call(Builtin::CreateElement, [
        [Builtin::Fragment] of Item,
        ["{}"] of Item,
        js.array(mapped),
      ])
    end

    def defer(node : Ast::Node, compiled : Compiled)
      case type = cache[node]
      when TypeChecker::Type
        case type.name
        when "Deferred"
          js.call(Builtin::Load, [compiled])
        when "Array"
          js.call(Builtin::PromiseAll, [compiled])
        end
      end || case node
      when Ast::InlineFunction
        ["("] + compiled + [")"]
      end || compiled
    end

    def gather_used(items : Array(Compiled))
      Used.new.tap { |used| items.each { |item| gather_used(item, used) } }
    end

    def gather_used(items : Compiled, used : Used)
      items.each { |item| gather_used(item, used) }
    end

    def gather_used(item : Item, used : Used)
      case item
      in Variable, Deferred, String, Asset, Await, Raw, Size, HiddenProp
      in Tag
        used.add(item)
      in SourceMapped, Function
        gather_used(item.value, used)
      in Indent
        gather_used(item.items, used)
      in Signal
        case value = item.value
        when Ast::Node
          used.add(value)
        end
      in Member
        case member = item.member
        when Ast::Node
          used.add(member)
        when Signal
          case value = member.value
          when Ast::Node
            used.add(value)
          end
        end
      in Encoder, Decoder, Record
        used.add(item)
      in Ast::Node
        used.add(item)
      in Builtin
        used.add(item)
      end
    end

    def tag(node : Ast::Node, type : TypeChecker::Checkable)
      case type
      when TypeChecker::Type
        id =
          type.name + type.parameters.size.to_s

        if tag = @tags[id]?
          artifacts.references.replace(node, tag.node)
        else
          tag =
            Tag.new(id, node)

          name =
            js.string(type.name)

          # pp type
          args =
            if !type.parameters.empty? && type.parameters.all?(&.label)
              [
                js.array(type.parameters.map { |item| [%("#{item.label}")] of Item }),
                name,
              ]
            else
              [
                [type.parameters.size.to_s] of Item,
                name,
              ]
            end

          add(node, tag, js.call(Builtin::Variant, args))

          @tags[id] = tag
        end

        [@tags[id]] of Item
      else
        unreachable! "Can't generate tag constructor for type: #{type}"
      end
    end

    # These functions are for looking up entities that the runtime uses
    # (Just, Nothing, Err, Ok, Main).

    def maybe
      ast
        .type_definitions
        .find!(&.name.value.==("Maybe"))
        .tap { |node| resolve node }
    end

    def result
      ast
        .type_definitions
        .find!(&.name.value.==("Result"))
        .tap { |node| resolve node }
    end

    def just
      node =
        maybe
          .fields
          .as(Array(Ast::TypeVariant))
          .find!(&.value.value.==("Just"))

      tag(node, cache[node])
    end

    def nothing
      node =
        maybe
          .fields
          .as(Array(Ast::TypeVariant))
          .find!(&.value.value.==("Nothing"))

      tag(node, cache[node])
    end

    def ok
      node =
        result
          .fields
          .as(Array(Ast::TypeVariant))
          .find!(&.value.value.==("Ok"))

      tag(node, cache[node])
    end

    def err
      node =
        result
          .fields
          .as(Array(Ast::TypeVariant))
          .find!(&.value.value.==("Err"))

      tag(node, cache[node])
    end
  end
end
