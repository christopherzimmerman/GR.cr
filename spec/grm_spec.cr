require "json"
require "./spec_helper"
require "../src/grm"

describe GRM do
  it "preserves native errors during cleanup and allows a subsequent plot" do
    expect_raises(GRM::Error, /GRM error \(merge\)/) do
      GRM.with_args do |args|
        GRM.args_push(args, "not_a_plot_key", "i", 1)
        GRM.merge(args)
      end
    end
    GRM.plot([1, 2], [1, 3], xlabel: "x", color: "red").should eq(1)
  ensure
    GRM.finalize
  end

  it "stores numeric matrices with dimensions and rejects ragged rows" do
    args = GRM::Args.new
    begin
      args["a"] = [[1, 2, 3], [4, 5, 6]]
      args["b"] = [[1.5_f32], [2.5_f32]]
      args["flag"] = true
      args["count"] = 2_u16
      flag = count = 0
      GRM::LibGRM.args_values(args.ptr, "flag", "i", pointerof(flag)).should eq(1)
      GRM::LibGRM.args_values(args.ptr, "count", "i", pointerof(count)).should eq(1)
      {flag, count}.should eq({1, 2})
      %w[a a_dims b b_dims].each { |key| args.contains?(key).should be_true }
      expect_raises(ArgumentError) { args["c"] = [[1], [2, 3]] }
      args.contains?("c").should be_false
    ensure
      args.delete
    end
  end

  it "transfers ownership of nested arguments only once" do
    parent = GRM::Args.new
    child = GRM::Args.new
    begin
      expect_raises(ArgumentError) { parent["bad"] = [child, child] }
      expect_raises(ArgumentError) { parent["bad"] = parent }
      child.deleted?.should be_false
      parent["series"] = [child]
      child.deleted?.should be_true
      expect_raises(ArgumentError) { child.clear }
      expect_raises(ArgumentError) { parent["other"] = child }
    ensure
      child.delete
      parent.delete
    end
  end

  it "allows a plot to be corrected after failed argument validation" do
    plot = GRM::Plot.new.heatmap
    expect_raises(ArgumentError, "z grid data is required") { plot.show }
    plot.data_z([[1, 2, 3], [4, 5, 6]])
    GRM.with_args(plot.build_series_args) do |args|
      cols = rows = 0
      GRM::LibGRM.args_values(args, "z_dims", "ii", pointerof(cols), pointerof(rows)).should eq(1)
      {cols, rows}.should eq({3, 2})
    end
    expect_png { |path| plot.save(path) }
  ensure
    GRM.finalize
  end

  it "passes histogram bin counts and bar colors to GRM" do
    plot = GRM::Plot.new.data([1, 2, 2, 3, 4]).histogram(3).color("red")
    GRM.with_args(plot.build_series_args) do |args|
      bins = color = 0
      GRM::LibGRM.args_values(args, "num_bins", "i", pointerof(bins)).should eq(1)
      GRM::LibGRM.args_values(args, "bar_color", "i", pointerof(color)).should eq(1)
      bins.should eq(3)
      color.should eq(2)
    end
    expect_png { |path| plot.save(path) }
  ensure
    GRM.finalize
  end

  it "can embed the graphics tree in an SVG export" do
    path = File.tempname("grm", ".svg")
    begin
      plot = GRM::Plot.new.data([1, 2, 3], [1, 4, 9]).color("red").xlabel("Distance").ylabel("Time")
      plot.save(path, export_xml: true)
      metadata = GR.getmetadata(path) || raise "Missing SVG metadata"
      metadata.should contain("<root")
      metadata.should contain("Distance")
      metadata.should contain("Time")
    ensure
      File.delete?(path)
      GRM.finalize
    end
  end

  it "exports a plot to PNG" do
    plot = GRM::Plot.new.data([1, 2, 3], [1, 4, 9])
    expect_png { |path| plot.save(path) }
  ensure
    GRM.finalize
  end

  it "exports a figure to PNG" do
    figure = GRM::Figure.new.add_plot(&.data([1, 2, 3], [1, 4, 9]))
    expect_png { |path| figure.save(path) }
    figure.title("Updated").xlabel("x").ylabel("y")
    expect_png { |path| figure.save(path) }
    figure.clear
    figure.to_json.should eq("{}")
    figure.to_html.should eq("")
  ensure
    GRM.finalize
  end

  it "exports separate subplots with their own data, kinds, and labels" do
    first = GRM::Plot.new.data([1, 2], [3, 4]).title("First")
    second = GRM::Plot.new.data([5, 6], [7, 8]).scatter.title("Second")
    figure = GRM::Figure.new(columns: 2).size(480, 240).add_plot(first).add_plot(second)
    expect_png { |path| figure.save(path) }

    plots = JSON.parse(figure.to_json)["subplots"].as_a
    plots.map(&.["title"].as_s).should eq(["First", "Second"])
    plots.map(&.["kind"].as_s).should eq(["line", "scatter"])
    plots.map(&.["series"].[0].["y"].as_a.map(&.as_f)).should eq([[3.0, 4.0], [7.0, 8.0]])
    figure.to_html("pair").should contain("Second")

    GRM.plot([1, 9, 1])
    first.title("Edited")
    figure.to_json.should contain("Edited")
  ensure
    GRM.finalize
  end

  it "uses native polar and triangular plot kinds" do
    coords = [0.2, 1.2, 2.4, 3.1]
    radius = [1.0, 2.0, 1.5, 3.0]
    [GRM::Plot.new.data(coords, radius).polar,
     GRM::Plot.new.data(coords, radius).polar_scatter,
     GRM::Plot.new.data(coords).polarhistogram,
     GRM::Plot.new.data([0, 1, 0, 1], [0, 0, 1, 1], [0, 1, 2, 4]).tricontour,
     GRM::Plot.new.data([0, 1, 0, 1], [0, 0, 1, 1], [0, 1, 2, 4]).trisurface,
     GRM::Plot.new.data([1, 2, 3]).pie].each do |plot|
      expect_png { |path| plot.save(path) }
    end
  ensure
    GRM.finalize
  end

  it "renders wireframes, density shades, and polar and nonuniform heatmaps through GRM" do
    z = [[1, 2, 3], [4, 5, 6]]
    plots = [
      GRM::Plot.new.data2d([0, 1, 2], [0, 1], z).wireframe,
      GRM::Plot.new.data([0, 0, 1, 2], [1, 0, 1, 2]).shade.options(x_bins: 24, y_bins: 24),
      GRM::Plot.new.data2d([0, 1, 2, 4], [0, 1, 3], z, edges: true).nonuniform_heatmap,
      GRM::Plot.new.data2d([30, 90, 150], [1, 2], z).polar_heatmap,
      GRM::Plot.new.data2d([0, 40, 110, 180], [0, 1, 3], z, edges: true).nonuniform_polar_heatmap,
    ]
    plots.each { |plot| expect_png { |path| plot.save(path) } }
  ensure
    GRM.finalize
  end

  it "validates volume shape and packs rendering data in native axis order" do
    expect_raises(ArgumentError) { GRM::Plot.new.data_volume([[[] of Int32]]) }
    grid = [[[0, 1, 2], [3, 4, 5]], [[6, 7, 8], [9, 10, 11]]]
    plot = GRM::Plot.new.data_volume(grid).volume
    GRM.with_args(plot.build_series_args) do |args|
      count = 0_u32
      data = Pointer(Float64).null
      GRM::LibGRM.args_first_value(args, "c", "D", pointerof(data), pointerof(count)).should eq(1)
      Slice.new(data, count).to_a.should eq([0, 6, 3, 9, 1, 7, 4, 10, 2, 8, 5, 11])
    end
    expect_raises(ArgumentError, /cubic grid/) { plot.isosurface.show }
  ensure
    GRM.finalize
  end

  it "serializes missing data as JSON null and preserves text" do
    label = %q(An "example": 1., NAN)
    plot = GRM::Plot.new.data([1, 2, 3], [0.1, Float64::NAN, 0.3]).title(label)
      .options(x_lim: {0.0, 4.0}, x_grid: true)
    doc = JSON.parse(plot.to_json)["subplots"][0]
    doc["title"].as_s.should eq(label)
    doc["series"][0]["y"][1].raw.should be_nil
    doc["x_lim"].as_a.map(&.as_f).should eq([0.0, 4.0])
    doc["x_grid"].as_i.should eq(1)
  ensure
    GRM.finalize
  end

  it "can switch figures immediately after finalize" do
    GRM.finalize
    GRM.switch(2).should eq(1)
    GRM.max_plot_id.should eq(2)
  ensure
    GRM.finalize
  end
end
