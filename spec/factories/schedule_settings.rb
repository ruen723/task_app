FactoryBot.define do
  factory :schedule_setting do
    association :user
    start_time { "07:00" }
    end_time { "08:00" }
  end
end
