require "./plot"

module GRM
  # Arranges plots in a row-major grid using GRM's native subplot layout.
  class Figure
    @@next_plot_id = 1

    getter plot_id : Int32

    @plots = [] of Plot
    @title : String?
    @xlabel : String?
    @ylabel : String?
    @size : Tuple(Int32, Int32)?
    @created = false

    def initialize(*, @columns : Int32 = 1)
      @plot_id = GRM::ERROR_MUTEX.synchronize do
        id = @@next_plot_id
        @@next_plot_id = id + 1
        id
      end
      validate_layout
    end

    def initialize(@plot_id : Int32, *, @columns : Int32 = 1)
      validate_layout
      GRM::ERROR_MUTEX.synchronize { @@next_plot_id = {@@next_plot_id, @plot_id + 1}.max }
    end

    private def validate_layout
      raise ArgumentError.new("plot ID must be non-negative") if @plot_id < 0
      raise ArgumentError.new("columns must be positive") if @columns <= 0
    end

    def add_plot(& : Plot -> Plot)
      add_plot(yield Plot.new)
    end

    def add_plot(plot : Plot)
      @plots << plot
      self
    end

    def show
      return self if @plots.empty?

      with_figure { GRM.plot }
      self
    end

    def save(path : String | Path, *, export_xml : Bool = false)
      return self if @plots.empty?

      with_figure do
        GRM.plot if export_xml
        GRM.export(path, export_xml)
      end
      self
    end

    # Default labels for the plots in this figure, replaced by subsequent calls.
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

    def size(width : Int32, height : Int32)
      raise ArgumentError.new("figure dimensions must be positive") unless width > 0 && height > 0
      @size = {width, height}
      self
    end

    def to_html(id : String? = nil) : String
      return "" if @plots.empty?

      with_figure { GRM.html(id) }
    end

    def to_json : String
      return "{}" if @plots.empty?

      with_figure { GRM.json }
    end

    def clear
      GRM::ERROR_MUTEX.synchronize do
        if @created
          GRM.switch(@plot_id)
          GRM.clear
        end
        @plots.clear
        @created = false
      end
      self
    end

    private def with_figure(&)
      GRM::ERROR_MUTEX.synchronize do
        GRM.with_args do |args|
          if size = @size
            GRM.args_push(args, "size", "ii", size[0], size[1])
          end
          push_subplots(args)
          GRM.switch(@plot_id)
          GRM.clear
          GRM.merge(args)
          @created = true
          yield
        end
      end
    end

    private def push_subplots(args)
      subplots = [] of LibGRM::ArgsT
      @plots.each_with_index do |plot, index|
        subplot = plot.build_subplot_args(@title, @xlabel, @ylabel)
        subplots << subplot
        GRM.args_push(subplot, "row", "i", index // @columns)
        GRM.args_push(subplot, "col", "i", index % @columns)
      end
      GRM.args_push(args, "subplots", "nA", subplots.size, subplots)
    rescue ex
      subplots.try &.each { |subplot| GRM.args_delete(subplot) }
      raise ex
    end
  end
end
