require "../gr_common/config"
require "./libgr"
require "../gr_common/native_memory"

module GR
  def setmetadata(metadata : String)
    LibGR.setmetadata(metadata.check_no_null_byte)
  end

  # Read embedded SVG or PDF metadata, returning nil if unavailable.
  def getmetadata(path : Path | String) : String?
    # In 0.73.29 gr_getmetadata closes the FILE* a second time after the
    # stream reader consumes it. Open the stream ourselves to avoid that.
    stream = GRCommon::NativeMemory.open(path.to_s.check_no_null_byte)
    return if stream.null?
    getmetadatafromstream(stream)
  end

  # Takes ownership of a C FILE* opened with the same runtime as GKS.
  def getmetadatafromstream(stream : Void*) : String?
    raise ArgumentError.new("null metadata stream") if stream.null?
    data = LibGR.getmetadatafromstream(stream)
    return if data.null?
    begin
      String.new(data)
    ensure
      GRCommon::NativeMemory.free(data)
    end
  end
end
