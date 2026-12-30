require "./gr_common/config.cr"
require "./gr_common/exceptions"
require "./gr_common/native_memory"
require "./grm/libgrm"
require "./grm/args"
require "./grm/plot"
require "./grm/figure"

module GRM
  extend self

  ERROR_MUTEX = Mutex.new(:reentrant)

  class Error < GRCommon::GRError
  end

  def check_error!(context : String? = nil)
    code = LibGRM.get_error_code.to_i32
    return if code == 0

    enum_value = LibGRM::ErrorT.from_value?(code)
    code_name = enum_value ? enum_value.to_s : code.to_s
    prefix = context ? "GRM error (#{context})" : "GRM error"
    raise Error.new("#{prefix}: #{code_name}")
  end

  def with_error_check(context : String? = nil, &)
    ERROR_MUTEX.synchronize do
      result = yield
      check_error!(context)
      result
    end
  end

  # Argument operations report errors directly. The global error code belongs
  # to the last plot operation and may still be set during cleanup.
  def args_new
    args = ERROR_MUTEX.synchronize { LibGRM.args_new }
    raise Error.new("Could not allocate GRM arguments") if args.null?
    args
  end

  def args_push(*args)
    result = ERROR_MUTEX.synchronize { LibGRM.args_push(*args) }
    raise Error.new("Could not push GRM argument") if result == 0
    result
  end

  def args_delete(args)
    ERROR_MUTEX.synchronize { LibGRM.args_delete(args) }
  end

  private def with_status_check(context, &)
    ERROR_MUTEX.synchronize do
      result = yield
      if result == 0
        check_error!(context)
        raise Error.new("GRM #{context} failed")
      end
      result
    end
  end

  def clear
    with_status_check("clear") { LibGRM.clear }
  end

  def render
    with_status_check("render") { LibGRM.render }
  end

  def process_tree
    with_status_check("process_tree") { LibGRM.process_tree }
  end

  def validate
    ERROR_MUTEX.synchronize { LibGRM.validate != 0 }
  end

  def finalize
    ERROR_MUTEX.synchronize { LibGRM.finalize }
  end

  def export(path, export_xml : Bool)
    export(path, export_xml ? 1 : 0)
  end

  def export(path, export_xml = 0)
    with_status_check("export") { LibGRM.export(path.to_s.check_no_null_byte, export_xml) }
  end

  def dump_html(plot_id)
    ERROR_MUTEX.synchronize do
      merge
      LibGRM.dump_html(plot_id || "grm")
    end
  end

  def dump_json_str
    ERROR_MUTEX.synchronize do
      merge
      LibGRM.dump_json_str
    end
  end

  def html(plot_id : String? = nil)
    if plot_id && !plot_id.matches?(/\A[A-Za-z0-9_-]+\z/)
      raise ArgumentError.new("invalid HTML plot ID")
    end
    copy_dump(dump_html(plot_id))
  end

  def json
    # GRM spells integral doubles with a trailing dot and uses NAN for gaps.
    # Keep quoted strings intact while making the dump valid JSON.
    copy_dump(dump_json_str).gsub(/"(?:[^"\\]|\\.)*"|(?<=\d)\.(?=[,}\]\s]|$)|-?(?:NAN|INF(?:INITY)?)/) do |token|
      if token.starts_with?('"')
        token
      elsif token == "."
        ".0"
      else
        "null"
      end
    end
  end

  def graphics_tree
    copy_dump(ERROR_MUTEX.synchronize { LibGRM.dump_graphics_tree_str })
  end

  private def copy_dump(pointer)
    # The dump routines return a static empty string when serialization fails.
    return "" if pointer.null? || pointer.value == 0
    begin
      String.new(pointer)
    ensure
      GRCommon::NativeMemory.free(pointer)
    end
  end

  def switch(id)
    with_status_check("switch") { LibGRM.switch(id.to_u32) }
  end

  def max_plot_id
    ERROR_MUTEX.synchronize do
      merge
      LibGRM.max_plot_id
    end
  end

  # Takes ownership of the arguments and releases them even if the block raises.
  def self.with_args(args : LibGRM::ArgsT = args_new, &)
    yield args
  ensure
    args_delete(args)
  end

  {% for operation in [:merge, :merge_hold, :merge_named, :merge_extended, :plot, :input] %}
    def {{ operation.id }}(args : Args, *rest, **options)
      {{ operation.id }}(args.ptr, *rest, **options)
    end
  {% end %}

  def merge(args : LibGRM::ArgsT? = nil)
    with_status_check("merge") { LibGRM.merge(args || Pointer(Void).null.as(LibGRM::ArgsT)) }
  end

  def merge_hold(args : LibGRM::ArgsT? = nil)
    with_status_check("merge_hold") { LibGRM.merge_hold(args || Pointer(Void).null.as(LibGRM::ArgsT)) }
  end

  def merge_named(args : LibGRM::ArgsT?, identificator : String)
    with_status_check("merge_named") { LibGRM.merge_named(args || Pointer(Void).null.as(LibGRM::ArgsT), identificator) }
  end

  def merge_extended(args : LibGRM::ArgsT? = nil, hold : Int32 = 0, identificator : String? = nil)
    name = identificator ? identificator.to_unsafe : Pointer(LibC::Char).null
    with_status_check("merge_extended") { LibGRM.merge_extended(args || Pointer(Void).null.as(LibGRM::ArgsT), hold, name) }
  end

  def plot(args : LibGRM::ArgsT? = nil)
    with_status_check("plot") { LibGRM.plot(args || Pointer(Void).null.as(LibGRM::ArgsT)) }
  end

  def input(args : LibGRM::ArgsT)
    ERROR_MUTEX.synchronize { LibGRM.input(args) != 0 }
  end

  def get_box(x1, y1, x2, y2, keep_aspect_ratio : Bool = false)
    ERROR_MUTEX.synchronize do
      result = LibGRM.get_box(x1, y1, x2, y2, keep_aspect_ratio ? 1 : 0, out x, out y, out width, out height)
      {x, y, width, height} unless result == 0
    end
  end

  def is3d(x, y)
    ERROR_MUTEX.synchronize { LibGRM.is3d(x, y) != 0 }
  end

  # High-level convenience helpers (Plot-based)
  def plot(x : Array(Number), y : Array(Number), z : Array(Number)? = nil,
           kind : String = "line", title : String? = nil,
           xlabel : String? = nil, ylabel : String? = nil, zlabel : String? = nil,
           color : String? = nil)
    if x.size != y.size
      raise GRCommon::DimensionMismatchError.new(
        "X and Y arrays must have equal length: x=#{x.size}, y=#{y.size}"
      )
    end

    if z && z.size != x.size
      raise GRCommon::DimensionMismatchError.new(
        "X and Z arrays must have equal length: x=#{x.size}, z=#{z.size}"
      )
    end

    if x.empty? || y.empty?
      raise GRCommon::InvalidDataError.new(
        "X and Y arrays cannot be empty"
      )
    end

    args = Args.new
    begin
      args.push("x", x.map(&.to_f64))
      args.push("y", y.map(&.to_f64))
      args.push("z", z.map(&.to_f64)) if z
      args.push("kind", kind)
      Args.push_labels(args.ptr, title, xlabel, ylabel, zlabel)
      Args.push_color(args.ptr, kind, color) if color
      plot(args)
    ensure
      args.delete
    end
  end

  private def show_plot(plot, title, *, xlabel = nil, ylabel = nil, zlabel = nil, color = nil)
    plot.title(title) if title
    plot.xlabel(xlabel) if xlabel
    plot.ylabel(ylabel) if ylabel
    plot.zlabel(zlabel) if zlabel
    plot.color(color) if color
    plot.show
  end

  def scatter(x : Array(Number), y : Array(Number),
              title : String? = nil,
              xlabel : String? = nil,
              ylabel : String? = nil,
              color : String? = nil)
    show_plot(Plot.new.data(x, y).scatter, title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def barplot(x : Array(Number), y : Array(Number),
              title : String? = nil,
              xlabel : String? = nil,
              ylabel : String? = nil,
              color : String? = nil)
    show_plot(Plot.new.data(x, y).barplot, title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def stairs(x : Array(Number), y : Array(Number),
             title : String? = nil,
             xlabel : String? = nil,
             ylabel : String? = nil,
             color : String? = nil)
    show_plot(Plot.new.data(x, y).stairs, title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def stem(x : Array(Number), y : Array(Number),
           title : String? = nil,
           xlabel : String? = nil,
           ylabel : String? = nil,
           color : String? = nil)
    show_plot(Plot.new.data(x, y).stem, title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def hexbin(x : Array(Number), y : Array(Number),
             title : String? = nil,
             xlabel : String? = nil,
             ylabel : String? = nil,
             color : String? = nil)
    show_plot(Plot.new.data(x, y).hexbin, title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def histogram(data : Array(Number),
                bins : Int32 = 50,
                title : String? = nil,
                xlabel : String? = nil,
                ylabel : String? = nil,
                color : String? = nil)
    show_plot(Plot.new.data(data).histogram(bins), title, xlabel: xlabel, ylabel: ylabel, color: color)
  end

  def plot3(x : Array(Number), y : Array(Number), z : Array(Number),
            title : String? = nil,
            xlabel : String? = nil,
            ylabel : String? = nil,
            zlabel : String? = nil,
            color : String? = nil)
    show_plot(Plot.new.data(x, y, z).plot3, title, xlabel: xlabel, ylabel: ylabel, zlabel: zlabel, color: color)
  end

  def scatter3(x : Array(Number), y : Array(Number), z : Array(Number),
               title : String? = nil,
               xlabel : String? = nil,
               ylabel : String? = nil,
               zlabel : String? = nil,
               color : String? = nil)
    show_plot(Plot.new.data(x, y, z).scatter3, title, xlabel: xlabel, ylabel: ylabel, zlabel: zlabel, color: color)
  end

  def surface(x : Array(Number), y : Array(Number), z : Array(Array(Number)),
              title : String? = nil,
              xlabel : String? = nil,
              ylabel : String? = nil,
              zlabel : String? = nil)
    show_plot(Plot.new.data2d(x, y, z).surface, title, xlabel: xlabel, ylabel: ylabel, zlabel: zlabel)
  end

  def contourf(x : Array(Number), y : Array(Number), z : Array(Array(Number)),
               title : String? = nil,
               xlabel : String? = nil,
               ylabel : String? = nil)
    show_plot(Plot.new.data2d(x, y, z).contourf, title, xlabel: xlabel, ylabel: ylabel)
  end

  def contour(x : Array(Number), y : Array(Number), z : Array(Array(Number)),
              title : String? = nil,
              xlabel : String? = nil,
              ylabel : String? = nil)
    show_plot(Plot.new.data2d(x, y, z).contour, title, xlabel: xlabel, ylabel: ylabel)
  end

  def polarhistogram(theta : Array(Number),
                     title : String? = nil,
                     color : String? = nil)
    show_plot(Plot.new.data(theta).polarhistogram, title, color: color)
  end

  def polar(theta : Array(Number), r : Array(Number),
            title : String? = nil,
            color : String? = nil)
    show_plot(Plot.new.data(theta, r).polar, title, color: color)
  end

  def heatmap(x : Array(Number), y : Array(Number), z : Array(Array(Number)),
              title : String? = nil,
              xlabel : String? = nil,
              ylabel : String? = nil)
    show_plot(Plot.new.data2d(x, y, z).heatmap, title, xlabel: xlabel, ylabel: ylabel)
  end

  def imshow(z : Array(Array(Number)),
             title : String? = nil)
    show_plot(Plot.new.data_image(z).imshow, title)
  end

  def isosurface(c : Array(Array(Array(Number))),
                 isovalue : Number? = nil,
                 title : String? = nil)
    plot = Plot.new.data_volume(c).isosurface
    plot.isovalue(isovalue) if isovalue
    show_plot(plot, title)
  end

  def shade(x : Array(Number), y : Array(Number), z : Array(Array(Number)),
            title : String? = nil,
            xlabel : String? = nil,
            ylabel : String? = nil)
    show_plot(Plot.new.data2d(x, y, z).shade, title, xlabel: xlabel, ylabel: ylabel)
  end

  def volume(c : Array(Array(Array(Number))),
             algorithm : String? = nil,
             title : String? = nil)
    plot = Plot.new.data_volume(c).volume
    plot.algorithm(algorithm) if algorithm
    show_plot(plot, title)
  end
end
