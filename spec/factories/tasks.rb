FactoryBot.define do
  factory :task do
    association :user
    name { "朝食" }
    planned_duration { 10 }
    position { 1 }
  end
end
