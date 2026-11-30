require "./spec_helper"

Dir
  .glob("./spec/errors/**/*")
  .select! { |file| File.file?(file) }
  .sort!
  .each do |file|
    it file do
      # Read and separate source from expected
      source, expected = File.read(file).split("-" * 80)

      # The exported entities (configuration before the source).
      exports =
        if source =~ /={80}/
          parts = source.split("=" * 80)
          source = parts[2]
          Array(String).from_yaml(YAML.parse(parts[1])["exports"].to_yaml)
        else
          [] of String
        end

      begin
        # Parse the source
        ast = Mint::Parser.parse(source.strip, file)
        ast.class.should eq(Mint::Ast)

        Mint::TypeChecker.check(ast, exports)

        # A spec without an expected error checks that there is none.
        fail "Expected an error but there was none." unless expected.strip.empty?
      rescue error : Mint::Error
        result =
          error.to_terminal.to_s.uncolorize

        fail diff(expected, result) unless result == expected.strip
      end
    end
  end
