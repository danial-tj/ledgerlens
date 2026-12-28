class CaptureModelFeedback < ActiveRecord::Migration[8.1]
  def change
    add_column :reviews, :model_evidence, :json
    add_column :reviews, :feedback, :string, limit: 12
    add_check_constraint :reviews,
      "feedback IS NULL OR (model_evidence IS NOT NULL AND feedback IN ('duplicate', 'distinct'))",
      name: "model_feedback_label"
  end
end
