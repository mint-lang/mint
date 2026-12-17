require "./spec_helper"

describe Mint::NamePool do
  it "returns next name" do
    pool = Mint::NamePool(String, Mint::StyleBuilder::Selector).new
    object = Mint::StyleBuilder::Selector.new

    pool.of("a", object).should eq("a")
    pool.of("a", object).should eq("a")
    pool.of("b", object).should eq("b")
    pool.of("c", object).should eq("c")
  end

  it "skips JavaScript reserved words when generating names sequentially" do
    pool = Mint::NamePool(Int32, Nil).new
    names = [] of String
    index = 0

    loop do
      name = pool.of(index, nil)
      break if name.size > 3
      names << name
      index += 1
    end

    %w[do if in for let new try var].each do |word|
      names.should_not contain(word)

      before = word[0...-1] + word[-1].pred
      before_index = names.index!(before)
      names[before_index + 1].should eq(word.succ)
    end
  end

  it "skips all ECMAScript keywords and strict-mode reserved identifiers" do
    reserved = %w[
      arguments await break case catch class const continue debugger default
      delete do else enum eval export extends false finally for function if
      implements import in instanceof interface let new null package private
      protected public return static super switch this throw true try typeof
      var void while with yield
    ]

    reserved.each do |word|
      before = word[0...-1] + word[-1].pred
      pool = Mint::NamePool(Int32, Nil).new(before)
      pool.of(0, nil).should eq(word.succ)
    end
  end
end
