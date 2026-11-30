require "rails_helper"

RSpec.describe "ダッシュボード" do
  let(:user) { FactoryBot.create(:user) }

  def displayed_minutes
    Nokogiri::HTML(response.body).css("dl > dt").to_h do |label|
      [ label.text.strip, label.next_element.text.strip ]
    end
  end

  it "未認証の場合はログイン画面へ案内する" do
    get dashboard_path

    expect(response).to redirect_to(new_session_path)
  end

  context "ログイン済みの場合" do
    before do
      post session_path, params: { username: user.username, password: user.password }
    end

    it "公開TOPからダッシュボードへ進める" do
      get root_path

      expect(response.body).to include(dashboard_path)
    end

    it "時間枠が未設定でもタスクを登録でき、設定への案内を表示する" do
      other_user = FactoryBot.create(:user)
      other_user.create_schedule_setting!(start_time: "07:00", end_time: "08:00")

      get dashboard_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("朝のスケジュール", "やることを追加しよう", new_task_path)
      expect(response.body).to include("時間枠が未設定です", edit_schedule_setting_path)
      expect(response.body).not_to include("時間枠を変更する")
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("#timeline-heading")&.text).to eq("タイムライン")
      expect(page.at_css('a[aria-label="時間枠を設定する"]')&.text).to eq("設定")
      expect(page.at_css('a[aria-label="やることを追加"]')&.text).to eq("＋")
      expect(displayed_minutes).to eq("やることの合計時間" => "0分")

      expect do
        post tasks_path, params: { task: { name: "朝食", planned_duration: "10" } }
      end.to change { user.tasks.count }.by(1)
      expect(response).to redirect_to(dashboard_path)
      follow_redirect!
      expect(displayed_minutes).to eq("やることの合計時間" => "10分")
      expect(Nokogiri::HTML(response.body).at_css(".timeline")).to be_nil
      expect(response.body).not_to include("timeline-status")
    end

    it "本人のタスクだけを実行順序で表示し、編集と時間枠変更へ案内する" do
      second = user.tasks.create!(name: "着替え", planned_duration: 5, position: 2)
      first = user.tasks.create!(name: "朝食", planned_duration: 10, position: 1)
      other_user = FactoryBot.create(:user)
      other_user.tasks.create!(name: "他人のタスク", planned_duration: 90, position: 1)
      other_user.create_schedule_setting!(start_time: "06:00", end_time: "09:00")
      user.create_schedule_setting!(start_time: "07:05", end_time: "08:05")

      get dashboard_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to match(/朝食.*10分.*着替え.*5分/m)
      expect(response.body).not_to include("他人のタスク", "時間枠が未設定です")
      expect(response.body).to include(edit_task_path(first), edit_task_path(second))
      expect(response.body).to include("時間枠を変更する", edit_schedule_setting_path)
      expect(displayed_minutes).to eq(
        "やることの合計時間" => "15分", "使える時間" => "60分", "自由時間" => "45分", "足りない時間" => "0分"
      )
      page = Nokogiri::HTML(response.body)
      timeline = page.at_css(".timeline")
      expect(timeline.css(".timeline-time").map(&:text)).to eq([ "7:05", "8:05" ])
      expect(page.css(".timeline-clock time").map { |time| [ time.text, time["datetime"] ] })
        .to eq([ [ "7:05", "07:05" ], [ "8:05", "08:05" ] ])
      expect(timeline.at_css(".timeline-frame")["style"]).to eq("--minutes: 60")
      expect(timeline.css(".timeline-block").map { |block| block["style"] }).to eq([ "--minutes: 10", "--minutes: 5" ])
      expect(timeline.css(".timeline-task-name").map(&:text)).to eq([ "朝食", "着替え" ])
      expect(timeline.css(".timeline-task-duration").map(&:text)).to eq([ "10分", "5分" ])
      colors = timeline.css(".timeline-block").map { |block| block["class"].split.last }
      expect(colors).to eq([ "task-color-#{first.id % 6}", "task-color-#{second.id % 6}" ])
      cards = Nokogiri::HTML(response.body).css(".dashboard-task")
      expect(cards.map { |card| card["class"].split.last }).to eq(colors)

      patch reorder_task_path(second), params: { direction: "up" }
      follow_redirect!
      blocks = Nokogiri::HTML(response.body).css(".timeline-block")
      expect(blocks.css(".timeline-task-name").map(&:text)).to eq([ "着替え", "朝食" ])
      expect(blocks.map { |block| block["class"].split.last }).to eq(colors.reverse)
      cards = Nokogiri::HTML(response.body).css(".dashboard-task")
      expect(cards.map { |card| card["class"].split.last }).to eq(colors.reverse)
    end

    it "HTMLに見えるタスク名を一覧とタイムラインでテキストとして表示する" do
      name = "<em>朝食</em>"
      FactoryBot.create(:task, user: user, name: name)
      FactoryBot.create(:schedule_setting, user: user)

      get dashboard_path

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      task = page.at_css(".dashboard-task p")
      timeline_name = page.at_css(".timeline-task-name")
      expect(task&.text).to eq("#{name}（10分）")
      expect(timeline_name&.text).to eq(name)
      expect(page.css(".dashboard-task em, .timeline-task-name em")).to be_empty
    end

    it "時間枠とタスクの保存後に最新の時間を表示する" do
      post schedule_setting_path, params: { schedule_setting: { start_time: "07:00", end_time: "08:00" } }
      follow_redirect!
      expect(displayed_minutes).to eq(
        "やることの合計時間" => "0分", "使える時間" => "60分", "自由時間" => "未計画", "足りない時間" => "0分"
      )
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".timeline-frame")["style"]).to eq("--minutes: 60")
      expect(page.css(".timeline-block")).to be_empty
      expect(page.css(".timeline-free, .timeline-overflow, .timeline-status")).to be_empty
      expect(page.at_css(".timeline-frame .timeline-empty")&.text).to eq("やることを追加しよう")

      post tasks_path, params: { task: { name: "朝食", planned_duration: "45" } }
      follow_redirect!
      expect(displayed_minutes).to include("やることの合計時間" => "45分", "自由時間" => "15分")
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".timeline-block")["style"]).to eq("--minutes: 45")
      expect(page.at_css(".timeline-free")["style"]).to eq("--minutes: 15")
      expect(page.at_css(".timeline-scroll + .timeline-status")&.text).to eq("自由時間：15分")
      expect(page.css(".timeline-overflow, .timeline-empty")).to be_empty

      task = user.tasks.sole
      patch task_path(task), params: { task: { planned_duration: "61" } }
      follow_redirect!
      expect(displayed_minutes).to include("やることの合計時間" => "61分", "自由時間" => "0分", "足りない時間" => "1分")
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".timeline-block")["style"]).to eq("--minutes: 61")
      expect(page.at_css(".timeline-overflow")["style"]).to eq("--minutes: 1")
      expect(page.at_css(".timeline-scroll + .timeline-status-overflow")&.text).to eq("予定時間オーバー：1分")
      expect(page.at_css(".timeline-free")).to be_nil

      patch schedule_setting_path, params: { schedule_setting: { start_time: "17:00", end_time: "18:01" } }
      follow_redirect!
      expect(displayed_minutes).to include("使える時間" => "61分", "自由時間" => "0分", "足りない時間" => "0分")
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".timeline-frame")["style"]).to eq("--minutes: 61")
      expect(page.css(".timeline-free, .timeline-overflow")).to be_empty
      expect(page.at_css(".timeline-scroll + .timeline-status")&.text).to eq("自由時間：0分")
      expect(page.css(".timeline-time").map(&:text)).to eq([ "17:00", "18:01" ])

      delete task_path(task)
      follow_redirect!
      expect(displayed_minutes).to include("やることの合計時間" => "0分", "自由時間" => "未計画", "足りない時間" => "0分")
      page = Nokogiri::HTML(response.body)
      expect(page.css(".timeline-block")).to be_empty
      expect(page.at_css(".timeline-frame")["style"]).to eq("--minutes: 61")
      expect(page.css(".timeline-free, .timeline-overflow, .timeline-status")).to be_empty
      expect(page.at_css(".timeline-frame .timeline-empty")&.text).to eq("やることを追加しよう")
    end
  end
end
