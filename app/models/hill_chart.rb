# A project's hill chart: every active to-do list and board, each at its point
# on the hill (at the bottom left until someone moves it). Seen by whoever sees
# the project; moved by whoever may change it.
class HillChart
  # The drawing: a bell curve across a WIDTH x HEIGHT box with a margin.
  WIDTH = 1000
  HEIGHT = 280
  MARGIN = 40
  BASE = HEIGHT - 30
  PEAK = 40

  Entry = Data.define(:trackable, :point) do
    def key
      "#{trackable.class.name.underscore}-#{trackable.id}"
    end

    def position
      point&.position || 0
    end

    def color
      point&.color || "pine"
    end

    def previous_position
      point&.previous_position
    end

    def label
      trackable.name
    end

    def kind
      trackable.is_a?(Board) ? "Board" : "To-do list"
    end
  end

  attr_reader :project

  def initialize(project)
    @project = project
  end

  def entries
    @entries ||= begin
      trackables = TodoList.where(project: project).active.ordered.to_a + Board.where(project: project).by_name.to_a
      points = HillChartPoint.where(project: project).includes(:snapshots).index_by { |point| [ point.trackable_type, point.trackable_id ] }
      trackables.map { |trackable| Entry.new(trackable: trackable, point: points[[ trackable.class.name, trackable.id ]]) }
    end
  end

  # Finds a list or board of this project from a key such as "board-3".
  def find_trackable(key)
    type, id = key.to_s.split("-", 2)
    case type
    when "todo_list" then TodoList.where(project: project).active.find(id)
    when "board" then Board.where(project: project).find(id)
    else raise ActiveRecord::RecordNotFound
    end
  end

  def self.x_for(position)
    MARGIN + (WIDTH - 2 * MARGIN) * position.to_f / 100
  end

  def self.y_for(position)
    t = position.to_f / 100
    BASE - (BASE - PEAK) * Math.exp(-((t - 0.5)**2) / (2 * 0.16**2))
  end

  # The SVG path of the hill, as a polyline smooth enough to read as a curve.
  def self.curve_path
    points = (0..100).map { |position| format("%.1f %.1f", x_for(position), y_for(position)) }
    "M #{points.first} L #{points.drop(1).join(' L ')}"
  end
end
