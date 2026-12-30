require "./config"

module GRCommon
  # :nodoc:
  module NativeMemory
    {% if flag?(:win32) %}
      # The official MinGW DLLs use MSVCRT even when Crystal uses UCRT.
      # Both the FILE* and the returned allocation must use GKS's runtime.
      CRT = {{ flag?(:msvc) ? "ucrtbase.dll" : "msvcrt.dll" }}

      private def self.symbol(name)
        handle = GRCommon::Windows.module_handle(CRT) || raise "Cannot locate #{CRT}"
        address = LibC.GetProcAddress(handle, name)
        raise "Cannot locate #{name} in #{CRT}" if address.null?
        address
      end

      def self.open(path)
        open = Proc(UInt16*, UInt16*, Void*).new(symbol("_wfopen"), Pointer(Void).null)
        open.call(path.to_utf16.to_unsafe, "rb".to_utf16.to_unsafe)
      end

      def self.free(data)
        free = Proc(Void*, Nil).new(symbol("free"), Pointer(Void).null)
        free.call(data.as(Void*))
      end
    {% else %}
      lib Stdio
        fun fopen(path : LibC::Char*, mode : LibC::Char*) : Void*
      end

      def self.open(path)
        Stdio.fopen(path, "rb")
      end

      def self.free(data)
        LibC.free(data)
      end
    {% end %}
  end
end
