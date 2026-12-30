require "./libgrm"

module GRM
  # Owns a native GRM argument container. Strings and numeric arrays are
  # copied by GRM. Inserting another `Args` transfers ownership of its native
  # container to the parent and invalidates the original Crystal handle.
  class Args
    @ptr : LibGRM::ArgsT
    getter? deleted : Bool

    # Borrows the underlying native pointer. The pointer becomes invalid
    # when its native owner deletes the container.
    def ptr : LibGRM::ArgsT
      raise ArgumentError.new("Argument container is already consumed or deleted") if @deleted
      @ptr
    end

    # :nodoc:
    def self.push_labels(args, title, xlabel, ylabel, zlabel = nil)
      GRM.args_push(args, "title", "s", title) if title
      GRM.args_push(args, "x_label", "s", xlabel) if xlabel
      GRM.args_push(args, "y_label", "s", ylabel) if ylabel
      GRM.args_push(args, "z_label", "s", zlabel) if zlabel
    end

    # GKS color indices 0 through 7.
    private COLORS      = %w[white black red green blue cyan yellow magenta]
    private COLOR_CODES = %w[w k r g b c y m]

    # :nodoc:
    def self.push_color(args, kind, color)
      name = color.downcase
      index = COLORS.index(name) || COLOR_CODES.index(name)
      raise ArgumentError.new("Unknown GRM color: #{color}") unless index

      key = case kind
            when "scatter", "scatter3", "polar_scatter" then "marker_color"
            when "barplot", "hist"                      then "bar_color"
            when "polar_histogram"                      then "face_color"
            else                                             "line_color"
            end
      GRM.args_push(args, key, "i", index)
    end

    def initialize
      @ptr = GRM.args_new
      @deleted = false
    end

    # Creates a container from native GRM keys and Crystal values.
    #
    # ```
    # args = GRM::Args.new(kind: "line", x: [1.0, 2.0], y: [2.0, 4.0])
    # begin
    #   GRM.plot(args)
    # ensure
    #   args.delete
    # end
    # ```
    def initialize(**args)
      initialize
      args.each { |key, value| push(key.to_s, value) }
    rescue ex
      delete
      raise ex
    end

    def initialize(args : Hash(String, _))
      initialize
      args.each { |key, value| push(key, value) }
    rescue ex
      delete
      raise ex
    end

    def initialize(args : Hash(Symbol, _))
      initialize
      args.each { |key, value| push(key.to_s, value) }
    rescue ex
      delete
      raise ex
    end

    # Releases the native container and any children it owns. Repeated
    # calls after deleting or transferring it are harmless.
    def delete
      return if @deleted
      @deleted = true
      GRM.args_delete(@ptr)
    end

    def finalize
      delete
    end

    def clear
      ERROR_MUTEX.synchronize { LibGRM.args_clear(ptr) }
    end

    def remove(key : String)
      ERROR_MUTEX.synchronize { LibGRM.args_remove(ptr, key) }
    end

    def contains?(key : String) : Bool
      ERROR_MUTEX.synchronize { LibGRM.args_contains(ptr, key) } == 1
    end

    def []=(key : String, value)
      push(key, value)
    end

    def push(key : String, value : String)
      GRM.args_push(ptr, key, "s", value.check_no_null_byte)
    end

    def push(key : String, value : Bool)
      push(key, value ? 1 : 0)
    end

    def push(key : String, value : Int)
      GRM.args_push(ptr, key, "i", value.to_i32)
    end

    def push(key : String, value : Float)
      GRM.args_push(ptr, key, "d", value.to_f64)
    end

    # Transfers a child container to this container. Use the parent to
    # manage its lifetime from this point on.
    def push(key : String, value : Args)
      raise ArgumentError.new("Argument container cannot own itself") if same?(value)
      GRM.args_push(ptr, key, "a", value.ptr)
      value.mark_deleted!
    end

    def push(key : String, values : Array(String))
      raise ArgumentError.new("Array value for key '#{key}' cannot be empty") if values.empty?
      ptrs = values.map(&.check_no_null_byte.to_unsafe)
      GRM.args_push(ptr, key, "nS", ptrs.size, ptrs.to_unsafe)
    end

    def push(key : String, values : Array(Int))
      raise ArgumentError.new("Array value for key '#{key}' cannot be empty") if values.empty?
      data = values.is_a?(Array(Int32)) ? values : values.map(&.to_i32)
      GRM.args_push(ptr, key, "nI", data.size, data.to_unsafe)
    end

    def push(key : String, values : Array(Float))
      raise ArgumentError.new("Array value for key '#{key}' cannot be empty") if values.empty?
      data = values.is_a?(Array(Float64)) ? values : values.map(&.to_f64)
      GRM.args_push(ptr, key, "nD", data.size, data.to_unsafe)
    end

    # Transfers distinct child containers to this container as a native
    # argument array, for example under the `subplots` or `series` key.
    def push(key : String, values : Array(Args))
      raise ArgumentError.new("Array value for key '#{key}' cannot be empty") if values.empty?
      if values.includes?(self) || values.uniq.size != values.size
        raise ArgumentError.new("Nested argument containers must be distinct from each other and their parent")
      end
      ptrs = values.map(&.ptr)
      GRM.args_push(ptr, key, "nA", ptrs.size, ptrs.to_unsafe)
      values.each(&.mark_deleted!)
    end

    # Stores a rectangular numeric matrix as a flat array and writes its
    # dimensions as `[columns, rows]` under `"<key>_dims"`.
    def push(key : String, values : Array(Array(T))) forall T
      raise ArgumentError.new("Array value for key '#{key}' cannot be empty") if values.empty?
      cols = values.first.size
      unless values.all? { |row| row.size == cols }
        raise ArgumentError.new("All rows in 2D array for key '#{key}' must have the same length")
      end
      push(key, values.flatten)
      push("#{key}_dims", [cols, values.size])
    end

    protected def mark_deleted!
      @deleted = true
    end
  end
end
