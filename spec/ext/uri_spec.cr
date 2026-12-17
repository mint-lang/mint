require "../spec_helper"

describe "URI.file_path" do
  it "returns unix file path" do
    URI.parse("file://etc/hosts").file_path.should eq("/hosts")
  end

  it "return unix file path" do
    URI.parse("file:///etc/hosts").file_path.should eq("/etc/hosts")
  end

  it "return windows file path" do
    URI.parse("file:///c:/project/readme.md").file_path.should eq("C:\\project\\readme.md")
    URI.parse("file:///C%3A/project/readme.md").file_path.should eq("C:\\project\\readme.md")
  end

  it "returns the file path of a sandbox URI" do
    URI.parse("sandbox:///tmp/0123abcd/Main.mint").file_path.should eq("/tmp/0123abcd/Main.mint")
  end

  it "raises for other schemes" do
    expect_raises(Exception, "Not a file path!") do
      URI.parse("https://example.com/Main.mint").file_path
    end
  end
end
