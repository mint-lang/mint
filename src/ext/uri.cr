class URI
  # Returns proper file path on Windows and Unix. The sandbox (the IDE on the
  # website) sends `sandbox://` URIs for the files in its temporary directory.
  def file_path : String
    raise "Not a file path!" unless scheme.in?("file", "sandbox")

    path =
      URI.decode(self.path.lchop("/"))

    if match = path.match_full(/([A-Z]):\/(.*)/i)
      "#{match[1].upcase}:\\#{match[2].gsub('/', '\\')}"
    else
      self.path
    end
  end
end
