module ApplicationHelper
  def task_color_class(task)
    "task-color-#{task.id % 6}"
  end
end
