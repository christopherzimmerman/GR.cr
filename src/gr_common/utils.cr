module GRCommon
  module Utils
    private def float64(a)
      Pointer(Float64).malloc(a.size) { |i| a[i].to_f64 }
    end

    private def int32(a)
      Pointer(Int32).malloc(a.size) { |i| a[i].to_i32 }
    end

    # Grid data is ordered by rows, with x varying fastest.
    private def grid_buffer(data : Array(Array(T)), width, height, name) forall T
      raise ArgumentError.new("invalid grid dimensions") unless width > 0 && height > 0
      unless data.size == height && data.all? { |row| row.size == width }
        raise ArgumentError.new("#{name} must have #{height} rows of #{width} elements")
      end
      data.flatten
    end

    private def grid_buffer(data, width, height, name)
      raise ArgumentError.new("invalid grid dimensions") unless width > 0 && height > 0
      ensure_buffer_size(data, width.to_i64 * height, name)
      data
    end

    # Nested volumes are indexed [x][y][z].
    private def volume_shape(data)
      nx = data.size
      ny = data.first?.try(&.size) || 0
      nz = data.first?.try(&.first?).try(&.size) || 0
      raise ArgumentError.new("expected a nonempty 3D volume") if nx == 0 || ny == 0 || nz == 0
      unless data.all? { |plane| plane.size == ny && plane.all? { |row| row.size == nz } }
        raise ArgumentError.new("volume must be rectangular")
      end
      {nx, ny, nz}
    end

    private def volume_x_fastest(data, nx, ny, nz)
      Array(Float64).new(nx * ny * nz) do |i|
        x = i % nx
        y = i // nx % ny
        z = i // (nx * ny)
        data[x][y][z].to_f64
      end
    end

    private def ensure_buffer_size(data, count, name)
      unless count >= 0 && data.size >= count
        raise ArgumentError.new("#{name} must contain at least #{count} elements")
      end
    end

    private def uint8_ptr(codes)
      slice = codes.is_a?(String) ? codes.to_slice : codes
      Pointer(UInt8).malloc(slice.size) { |i| slice[i].to_u8 }
    end

    # Converts a String to a C string (null-terminated UInt8 pointer)
    def to_cchar(s)
      cp = Pointer(UInt8).malloc(s.bytesize + 1)
      cp.copy_from(s.to_unsafe, s.bytesize)
      cp[s.bytesize] = 0
      cp
    end

    # :nodoc:
    # Validate that all arrays have the same length.
    def ensure_same_length(*arrays)
      return 0 if arrays.empty?

      size = arrays.first.size
      arrays.each do |array|
        raise ArgumentError.new("size mismatch") unless array.size == size
      end
      size
    end
  end
end
