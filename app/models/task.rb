class Task < ApplicationRecord
  belongs_to :user

  validates :name, presence: true, length: { maximum: 50 }
  validates :planned_duration, presence: true, numericality: { only_integer: true, in: 1..1440 }
  validates :position, numericality: { only_integer: true, greater_than: 0 }
  validate :integer_inputs_match_cast_values

  private

  # Railsの整数型変換で入力と異なる値が保存されるのを防ぐ。
  def integer_inputs_match_cast_values
    %i[planned_duration position].each do |attribute|
      next if errors[attribute].any?

      raw_value = read_attribute_before_type_cast(attribute)
      next unless raw_value.is_a?(String)

      cast_value = public_send(attribute)
      next if cast_value&.positive? && raw_value.match?(/\A\+?0*#{cast_value}\z/)

      errors.add(attribute, :invalid)
    end
  end
end
