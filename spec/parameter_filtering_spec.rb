require "rails_helper"

RSpec.describe "パラメータログのフィルタリング" do
  let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

  it "フォームの入力内容と既存の認証情報を伏せ、無関係な項目を残す" do
    params = {
      "username" => "dummy_login",
      "password" => "dummy_password",
      "user" => { "username" => "dummy_signup", "password_confirmation" => "dummy_confirmation" },
      "task" => { "name" => "dummy_task", "planned_duration" => "10", "position" => "1" },
      "schedule_setting" => { "start_time" => "07:00", "end_time" => "08:00" },
      "authenticity_token" => "dummy_token",
      "controller" => "tasks",
      "action" => "create"
    }

    expect(filter.filter(params)).to eq(
      "username" => "[FILTERED]",
      "password" => "[FILTERED]",
      "user" => { "username" => "[FILTERED]", "password_confirmation" => "[FILTERED]" },
      "task" => { "name" => "[FILTERED]", "planned_duration" => "[FILTERED]", "position" => "1" },
      "schedule_setting" => { "start_time" => "[FILTERED]", "end_time" => "[FILTERED]" },
      "authenticity_token" => "[FILTERED]",
      "controller" => "tasks",
      "action" => "create"
    )
  end

  it "配列や想定外の階層でも対象項目を伏せ、似た名前のキーは残す" do
    params = {
      "task" => [ { "name" => "dummy_task" } ],
      "unexpected" => { "task" => { "name" => "dummy_task" }, "username" => "dummy_user" },
      "planned_duration" => "10",
      "start_time" => "07:00",
      "end_time" => "08:00",
      "name" => "unrelated",
      "username_hint" => "unrelated"
    }

    expect(filter.filter(params)).to eq(
      "task" => [ { "name" => "[FILTERED]" } ],
      "unexpected" => { "task" => { "name" => "[FILTERED]" }, "username" => "[FILTERED]" },
      "planned_duration" => "[FILTERED]",
      "start_time" => "[FILTERED]",
      "end_time" => "[FILTERED]",
      "name" => "unrelated",
      "username_hint" => "unrelated"
    )
  end
end
