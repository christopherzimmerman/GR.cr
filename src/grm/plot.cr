require "./args"
require "../gr_common/utils"

module GRM
  # Configures one GRM subplot. Chain data, plot type, labels, and native
  # options, then call `show` or `save`. A new plot defaults to a line.
  #
  # ```
  # GRM::Plot.new.data([0, 1, 2], [1, 2, 4])
  #   .scatter
  #   .xlabel("Time")
  #   .options(x_grid: false)
  #   .save("scatter.png")
  # ```
  class Plot
    include GRCommon::Utils

    alias Option = Bool | Int32 | Float64 | String | Array(Int32) | Array(Float64) | Tuple(Float64, Float64)

    @options = {} of String => Option
    @title : String?
    @xlabel : String?
    @ylabel : String?
    @zlabel : String?
    @x_data : Array(Float64)?
    @y_data : Array(Float64)?
    @z_data : Array(Float64)?
    @c_data : Array(Float64)?
    @c_dims : Array(Int32)?
    @volume : Array(Array(Array(Float64)))?
    @z_dims : Array(Int32)?
    @nbins : Int32?
    @isovalue : Float64?
    @algorithm : String?

    getter kind : String?
    getter color : String?

    # Builds a native argument container for this plot. The caller owns
    # it and can use `GRM.with_args` to release it after use.
    def build_series_args : LibGRM::ArgsT
      args = GRM.args_new
      kind = @kind || "line"
      # GRM selects the nonuniform Cartesian renderer from coordinate spacing.
      GRM.args_push(args, "kind", "s", kind == "nonuniform_heatmap" ? "heatmap" : kind)
      push_data(args, kind)
      push_options(args, kind)
      args
    rescue ex
      GRM.args_delete(args) if args
      raise ex
    end

    private def push_data(args, kind)
      case kind
      when "line", "scatter", "barplot", "stairs", "stem", "hexbin"
        push_xy(args)
        push_vector(args, "z", @z_data) if @z_data && !@z_dims && kind.in?("line", "scatter")
      when "shade"
        push_shade(args)
      when "polar_line", "polar_scatter"
        push_xy(args, "theta", "r")
      when "plot3", "line3", "scatter3", "tricontour", "trisurface"
        push_xyz(args)
      when "hist", "histogram", "pie"
        push_vector(args, "x", @x_data)
      when "polar_histogram"
        push_vector(args, "theta", @x_data)
      else
        push_field(args, kind)
      end
    end

    private def push_field(args, kind)
      case kind
      when "surface", "contour", "contourf", "wireframe"
        @z_dims ? push_z_grid(args, include_dims: false) : push_xyz(args)
      when "heatmap", "nonuniform_heatmap"
        push_heatmap(args)
      when "polar_heatmap", "nonuniform_polar_heatmap"
        push_heatmap(args, polar: true)
      when "imshow"
        push_c_grid(args)
      when "isosurface", "volume"
        push_volume(args, kind)
      else
        raise ArgumentError.new("unsupported kind: #{kind}")
      end
    end

    private def push_options(args, kind)
      if color = @color
        Args.push_color(args, kind, color)
      end
      if nbins = @nbins
        GRM.args_push(args, "num_bins", "i", nbins)
      end
      if isovalue = @isovalue
        GRM.args_push(args, "isovalue", "d", isovalue) if kind == "isosurface"
      end
      if algorithm = @algorithm
        GRM.args_push(args, "algorithm", "s", algorithm) if kind == "volume"
      end
      @options.each { |key, value| push_option(args, key, value) }
    end

    private def push_option(args, key, value)
      case value
      when Bool                    then GRM.args_push(args, key, "i", value ? 1 : 0)
      when Int32                   then GRM.args_push(args, key, "i", value)
      when Float64                 then GRM.args_push(args, key, "d", value)
      when String                  then GRM.args_push(args, key, "s", value)
      when Array(Int32)            then GRM.args_push(args, key, "nI", value.size, value)
      when Array(Float64)          then GRM.args_push(args, key, "nD", value.size, value)
      when Tuple(Float64, Float64) then GRM.args_push(args, key, "dd", value[0], value[1])
      end
    end

    # :nodoc:
    def build_subplot_args(title = nil, xlabel = nil, ylabel = nil)
      args = build_series_args
      Args.push_labels(args, title || @title, xlabel || @xlabel, ylabel || @ylabel, @zlabel)
      args
    rescue ex
      GRM.args_delete(args) if args
      raise ex
    end

    # Sets a single vector of samples for a histogram, polar histogram,
    # or pie chart.
    def data(x : Array(Number))
      @x_data = x.map(&.to_f64)
      @y_data = @z_data = @z_dims = nil
      self
    end

    # Sets matching x and y vectors for Cartesian plots. For polar
    # plots these vectors represent angle in radians and radius.
    def data(x : Array(Number), y : Array(Number))
      raise ArgumentError.new("x and y arrays must have the same size") if x.size != y.size
      @x_data = x.map(&.to_f64)
      @y_data = y.map(&.to_f64)
      @z_data = @z_dims = nil
      self
    end

    # Sets matching x, y and z vectors for 3D or scattered-data plots.
    def data(x : Array(Number), y : Array(Number), z : Array(Number))
      raise ArgumentError.new("x, y, and z arrays must have the same size") if x.size != y.size || x.size != z.size
      @x_data = x.map(&.to_f64)
      @y_data = y.map(&.to_f64)
      @z_data = z.map(&.to_f64)
      @z_dims = nil
      self
    end

    private def grid_size(grid, name)
      raise ArgumentError.new("#{name} must be non-empty") if grid.empty?
      cols = grid.first.size
      raise ArgumentError.new("#{name} must be non-empty") if cols == 0
      unless grid.all? { |row| row.size == cols }
        raise ArgumentError.new("all rows of #{name} must have the same length")
      end
      {grid.size, cols}
    end

    # Sets a grid indexed as `z[row][column]`, with x along columns and
    # y along rows. Set `edges: true` for heatmaps with one more
    # coordinate than cells along each axis. With a polar heatmap, x
    # means theta and y means radius. Polar edges are converted to centers.
    def data2d(x : Array(Number), y : Array(Number), z : Array(Array(Number)), *, edges : Bool = false)
      rows, cols = grid_size(z, "z")
      extra = edges ? 1 : 0
      raise ArgumentError.new("x length must be #{cols + extra}") unless x.size == cols + extra
      raise ArgumentError.new("y length must be #{rows + extra}") unless y.size == rows + extra

      @x_data = x.map(&.to_f64)
      @y_data = y.map(&.to_f64)
      set_z_grid(z, rows, cols)
    end

    # Sets a heatmap grid whose coordinates are inferred from the dimensions.
    def data_z(z : Array(Array(Number)))
      @x_data = @y_data = nil
      set_z_grid(z, *grid_size(z, "z"))
    end

    private def set_z_grid(z, rows, cols)
      @z_data = z.flatten.map(&.to_f64)
      @z_dims = [cols, rows]
      self
    end

    # Sets image samples in row order for `imshow`. All rows must have
    # the same number of columns.
    def data_image(c : Array(Array(Number)))
      rows, cols = grid_size(c, "c")

      @volume = nil
      @c_data = c.flatten.map(&.to_f64)
      @c_dims = [cols, rows]
      self
    end

    # Volumes are indexed [x][y][z].
    def data_volume(c : Array(Array(Array(Number))))
      volume_shape(c)
      @volume = c.map(&.map(&.map(&.to_f64)))
      @c_data = @c_dims = nil
      self
    end

    def kind(value : String)
      @kind = value == "polar" ? "polar_line" : value
      self
    end

    # Forwards additional arguments using their native GRM names.
    def option(key : String, value : Option)
      @options[key] = value
      self
    end

    # Sets native GRM keys in one call. For example,
    # `options(x_lim: {0.0, 5.0}, colormap: 44, x_grid: false)`.
    def options(**values)
      values.each { |key, value| option(key.to_s, value) }
      self
    end

    def scatter
      @kind = "scatter"
      self
    end

    def barplot
      @kind = "barplot"
      self
    end

    def stairs
      @kind = "stairs"
      self
    end

    def stem
      @kind = "stem"
      self
    end

    def hexbin(bins : Int32? = nil)
      @nbins = bins
      kind("hexbin")
    end

    def histogram(bins : Int32 = 50)
      raise ArgumentError.new("bins must be positive") unless bins > 0
      @kind = "hist"
      @nbins = bins
      self
    end

    def plot3
      @kind = "plot3"
      self
    end

    def scatter3
      @kind = "scatter3"
      self
    end

    # Selects a surface plot. Grid dimensions are inferred from the supplied data.
    def surface(m : Int32? = nil, n : Int32? = nil)
      @kind = "surface"
      self
    end

    def contourf(m : Int32? = nil, n : Int32? = nil)
      @kind = "contourf"
      self
    end

    def contour(m : Int32? = nil, n : Int32? = nil)
      @kind = "contour"
      self
    end

    def heatmap(m : Int32? = nil, n : Int32? = nil)
      @kind = "heatmap"
      self
    end

    def imshow
      @kind = "imshow"
      self
    end

    def isosurface
      @kind = "isosurface"
      self
    end

    # Selects a polar histogram of angles in radians. GRM chooses the bin
    # count when `bins` is omitted.
    def polarhistogram(bins : Int32? = nil)
      @nbins = bins
      kind("polar_histogram")
    end

    def polar
      kind("polar_line")
    end

    {% for kind in %w[wireframe tricontour trisurface nonuniform_heatmap polar_heatmap nonuniform_polar_heatmap polar_scatter pie] %}
      def {{ kind.id }}
        kind({{ kind }})
      end
    {% end %}

    def shade(m : Int32? = nil, n : Int32? = nil)
      @kind = "shade"
      self
    end

    def volume
      @kind = "volume"
      self
    end

    def isovalue(value : Number)
      @isovalue = value.to_f64
      self
    end

    def algorithm(value : String)
      unless value.in?("emission", "absorption", "mip")
        raise ArgumentError.new("unknown volume algorithm: #{value}")
      end
      @algorithm = value
      self
    end

    def title(text : String)
      @title = text
      self
    end

    def xlabel(text : String)
      @xlabel = text
      self
    end

    def ylabel(text : String)
      @ylabel = text
      self
    end

    def zlabel(text : String)
      @zlabel = text
      self
    end

    def color(color : String)
      @color = color
      self
    end

    # :nodoc:
    def publish
      GRM::ERROR_MUTEX.synchronize do
        GRM.with_args(build_subplot_args) do |args|
          GRM.switch(0)
          GRM.clear
          GRM.plot(args)
        end
      end
    end

    # Draws this plot on the current workstation.
    def show
      publish
      self
    end

    def render
      show
    end

    # Writes this plot to a file. The filename extension selects the
    # format. Set `export_xml` to attach the graphics tree to supported
    # formats such as SVG.
    def save(path : String | Path, *, export_xml : Bool = false)
      GRM::ERROR_MUTEX.synchronize do
        publish
        GRM.export(path, export_xml)
      end
      self
    end

    # Returns a JSTerm HTML fragment for this plot. See `GRM.html` for
    # embedding requirements.
    def to_html(plot_id : String? = nil) : String
      with_merged_plot { GRM.html(plot_id) }
    end

    # Serializes the current plot data and options as JSON.
    def to_json : String
      with_merged_plot { GRM.json }
    end

    private def with_merged_plot(&)
      GRM::ERROR_MUTEX.synchronize do
        GRM.with_args(build_subplot_args) do |args|
          GRM.switch(0)
          GRM.clear
          GRM.merge(args)
          yield
        end
      end
    end

    private def push_vector(args, key, values)
      raise ArgumentError.new("#{key} data is required") if values.nil? || values.empty?
      GRM.args_push(args, key, "nD", values.size, values)
    end

    private def push_xy(args, x_key = "x", y_key = "y")
      push_vector(args, x_key, @x_data)
      push_vector(args, y_key, @y_data)
    end

    private def push_shade(args)
      x, y = @x_data, @y_data
      if @z_dims && x && y
        push_vector(args, "x", y.flat_map { x })
        push_vector(args, "y", y.flat_map { |value| Array.new(x.size, value) })
      else
        push_xy(args)
      end
    end

    private def push_xyz(args)
      raise ArgumentError.new("z must be a vector for this plot") if @z_dims
      push_xy(args)
      push_vector(args, "z", @z_data)
    end

    private def push_z_grid(args, include_dims : Bool)
      z_data = @z_data
      z_dims = @z_dims
      raise ArgumentError.new("z grid data is required") unless z_data && z_dims

      if include_dims
        GRM.args_push(args, "z_dims", "ii", z_dims[0], z_dims[1])
      else
        x, y = @x_data, @y_data
        unless x && y && x.size == z_dims[0] && y.size == z_dims[1]
          raise ArgumentError.new("expected one coordinate per grid column and row")
        end
        push_xy(args)
      end
      push_vector(args, "z", z_data)
    end

    private def push_heatmap(args, *, polar = false)
      push_z_grid(args, include_dims: true)
      x, y, dims = @x_data, @y_data, @z_dims
      if x && y && dims
        x, y = heatmap_coordinates(x, y, dims[0], polar)
        push_vector(args, polar ? "theta" : "x", x)
        push_vector(args, polar ? "r" : "y", y)
      end
    end

    private def heatmap_coordinates(x, y, columns, polar)
      # GRM's polar renderer reads one theta and one radius per cell. Its
      # Cartesian renderer expects edges only when their spacing is irregular.
      edges = x.size > columns
      return edges ? {cell_centers(x), cell_centers(y)} : {x, y} if polar
      irregular = !equidistant?(x) || !equidistant?(y)
      if edges && !irregular
        {cell_centers(x), cell_centers(y)}
      elsif !edges && irregular
        {cell_edges(x), cell_edges(y)}
      else
        {x, y}
      end
    end

    private def equidistant?(coordinates)
      return true if coordinates.size < 3
      step = coordinates[1] - coordinates[0]
      coordinates.each_cons_pair.all? { |left, right| ((right - left) - step).abs <= 1e-9 }
    end

    private def cell_centers(edges)
      edges.each_cons_pair.map { |left, right| (left + right) / 2 }.to_a
    end

    private def cell_edges(centers)
      if centers.size == 1
        return [centers[0] - 0.5, centers[0] + 0.5]
      end
      edges = cell_centers(centers)
      edges.unshift(2 * centers[0] - edges[0])
      edges << 2 * centers[-1] - edges[-1]
    end

    private def push_c_grid(args)
      c_data = @c_data
      c_dims = @c_dims
      raise ArgumentError.new("image data is required") unless c_data && c_dims
      GRM.args_push(args, "c", "nD", c_data.size, c_data)
      GRM.args_push(args, "c_dims", "ii", c_dims[0], c_dims[1])
    end

    private def push_volume(args, kind)
      volume = @volume || raise ArgumentError.new("volume data is required")
      nx, ny, nz = volume_shape(volume)
      values = kind == "isosurface" ? isosurface_values(volume, nx, ny, nz) : volume_x_fastest(volume, nx, ny, nz)
      GRM.args_push(args, "c", "nD", values.size, values)
      GRM.args_push(args, "c_dims", "nI", 3, [nx, ny, nz])
    end

    private def isosurface_values(volume, nx, ny, nz)
      unless nx == ny && ny == nz && nx >= 2
        raise ArgumentError.new("GRM isosurface requires a cubic grid with at least two voxels per axis")
      end
      values = volume.flatten
      low, high = values.minmax
      unless values.all?(&.finite?) && low < high
        raise ArgumentError.new("isosurface requires finite and varying data")
      end
      values
    end
  end
end
