require "rails_helper"

RSpec.describe "ダッシュボードの時間の見える化" do
  def timeline_bounds(selector = ".timeline-frame, .timeline-block")
    expect(page).to have_css(".timeline-frame")

    page.evaluate_script(<<~JS, selector)
      Array.from(document.querySelectorAll(arguments[0]), (element) => {
        const { top, bottom, height } = element.getBoundingClientRect()
        return { top, bottom, height }
      })
    JS
  end

  def expect_centered_label(selector, region)
    label, = timeline_bounds(selector)
    expect(label["height"]).to be > 0
    expect((label["top"] + label["bottom"]) / 2.0).to be_within(0.5).of((region["top"] + region["bottom"]) / 2.0)
  end

  def expect_times_at_frame_edges(frame)
    expect(page).to have_css(".timeline-time-start", visible: :visible)
    expect(page).to have_css(".timeline-time-end", visible: :visible)
    start_time, end_time = timeline_bounds(".timeline-time")
    expect((start_time["top"] + start_time["bottom"]) / 2.0).to be_within(0.5).of(frame["top"])
    expect((end_time["top"] + end_time["bottom"]) / 2.0).to be_within(0.5).of(frame["bottom"])
    expect(start_time["bottom"]).to be <= end_time["top"]
    clock, = timeline_bounds(".timeline-clock")
    expect(clock["height"]).to eq(1)
  end

  def log_in(user)
    visit new_session_path
    fill_in "ユーザー名", with: user.username
    fill_in "パスワード", with: user.password
    click_button "ログイン"
    expect(page).to have_current_path(dashboard_path)
  end

  it "枠とタスクを同じ尺度・起点で描画し、時間枠を短くしてもタスクの高さを維持する" do
    user = FactoryBot.create(:user)
    setting = user.create_schedule_setting!(start_time: "07:00", end_time: "07:20")
    user.tasks.create!(name: "歯磨き", planned_duration: 1, position: 1)
    user.tasks.create!(name: "朝食", planned_duration: 19, position: 2)

    log_in(user)

    frame, first, second = timeline_bounds
    expect([ frame["height"], first["height"], second["height"] ]).to eq([ 60, 3, 57 ])
    expect(first["top"]).to eq(frame["top"])
    expect(second["top"]).to eq(first["bottom"])
    expect(second["bottom"]).to eq(frame["bottom"])

    expect(page).to have_no_css(".timeline-free", visible: :all)
    expect(page).to have_css(".timeline-block .timeline-label", text: /朝食\s+19分/, visible: :visible)
    expect_centered_label(".timeline-block:nth-child(2) .timeline-label", second)
    expect(page).to have_css(".timeline-block .timeline-label", text: /歯磨き\s+1分/, visible: :hidden)

    setting.update!(end_time: "08:00")
    visit dashboard_path
    expect(page).to have_css(".timeline-free .timeline-label", text: "自由時間（40分）", visible: :visible)
    free, = timeline_bounds(".timeline-free")
    expect(free["height"]).to eq(120)
    expect_centered_label(".timeline-free .timeline-label", free)

    setting.update!(end_time: "07:21")
    visit dashboard_path
    frame, first, second = timeline_bounds
    free, = timeline_bounds(".timeline-free")
    expect(free["height"]).to eq(3)
    expect(page).to have_css(".timeline-free .timeline-label", text: "自由時間（1分）", visible: :hidden)
    expect(free["top"]).to eq(second["bottom"])
    expect(free["bottom"]).to eq(frame["bottom"])
    expect_times_at_frame_edges(frame)

    setting.update!(end_time: "07:19")
    visit dashboard_path

    frame, first, second = timeline_bounds
    expect([ frame["height"], first["height"], second["height"] ]).to eq([ 57, 3, 57 ])
    expect(first["top"]).to eq(frame["top"])
    expect(second["top"]).to eq(first["bottom"])
    overflow, = timeline_bounds(".timeline-overflow")
    expect(overflow["height"]).to eq(3)
    expect(overflow["top"]).to eq(frame["bottom"])
    expect(overflow["bottom"]).to eq(second["bottom"])
    expect_times_at_frame_edges(frame)

    user.tasks.create!(name: "工作", planned_duration: 1440, position: 3)
    visit dashboard_path
    frame, _, second, third = timeline_bounds
    overflow, = timeline_bounds(".timeline-overflow")
    expect(third["height"]).to eq(4320)
    expect(third["top"]).to eq(second["bottom"])
    expect(overflow["height"]).to eq(4323)
    expect(overflow["top"]).to eq(frame["bottom"])
    expect(overflow["bottom"]).to eq(third["bottom"])
    expect(page.evaluate_script(<<~JS)).to eq(true)
      (() => {
        const scroll = document.querySelector(".timeline-scroll")
        scroll.scrollTop = scroll.scrollHeight
        return document.querySelector(".timeline-overflow").getBoundingClientRect().bottom
          <= scroll.getBoundingClientRect().bottom
      })()
    JS
  end

  it "タスク未登録でも時間枠の高さを維持し、短い枠では登録リンクから案内する" do
    user = FactoryBot.create(:user)
    setting = user.create_schedule_setting!(start_time: "07:00", end_time: "07:40")
    log_in(user)

    expect(page).to have_css(".timeline-frame .timeline-empty", text: "やることを追加しよう")
    frame, = timeline_bounds(".timeline-frame")
    expect(frame["height"]).to eq(120)
    expect_centered_label(".timeline-frame .timeline-empty", frame)
    expect_times_at_frame_edges(frame)

    setting.update!(end_time: "07:01")
    visit dashboard_path
    expect(page).to have_css(".timeline-frame .timeline-empty", text: "やることを追加しよう", visible: :hidden)
    frame, = timeline_bounds(".timeline-frame")
    expect(frame["height"]).to eq(3)
    expect(page).to have_no_css(".timeline-time", visible: :visible)
    expect(page).to have_css(".timeline-clock", text: /開始 7:00.*終了 7:01/m)
    clock, = timeline_bounds(".timeline-clock")
    expect(clock["height"]).to be > 1
    expect(page).to have_link("＋", href: new_task_path)
  end

  it "画面幅に合わせてカードを配置し、時間尺度と操作サイズを維持する" do
    user = FactoryBot.create(:user)
    user.create_schedule_setting!(start_time: "07:00", end_time: "07:20")
    user.tasks.create!(name: "長い名前のやること" * 5, planned_duration: 10, position: 1)
    user.tasks.create!(name: "朝食", planned_duration: 10, position: 2)
    log_in(user)

    window = page.current_window
    original_size = window.size

    begin
      { 320 => false, 375 => true, 768 => true, 1280 => true }.each do |width, side_by_side|
        window.resize_to(width, 900)
        expect(page.evaluate_script("window.innerWidth")).to eq(width)
        expect(page.evaluate_script(<<~JS, side_by_side)).to eq(true), "#{width}pxでカードの配置または操作サイズが崩れています"
          (() => {
            const [timeline, tasks] = document.querySelectorAll(".dashboard-card")
            const left = timeline.getBoundingClientRect()
            const right = tasks.getBoundingClientRect()
            const correctOrder = arguments[0] ? left.right <= right.left : left.bottom <= right.top
            const fits = document.documentElement.scrollWidth <= window.innerWidth
            const buttonsFit = [...tasks.querySelectorAll(".ui-action, button")].every((button) => {
              const { width, height, right: edge } = button.getBoundingClientRect()
              return width >= 44 && height >= 44 && edge <= right.right
            })
            const colorsMatch = [...tasks.querySelectorAll(".dashboard-task")].every((task, index) =>
              getComputedStyle(task).backgroundColor === getComputedStyle(timeline.querySelectorAll(".timeline-block")[index]).backgroundColor
            )
            return correctOrder && fits && buttonsFit && colorsMatch
          })()
        JS
        frame, first, second = timeline_bounds
        expect([ frame["height"], first["height"], second["height"] ]).to eq([ 60, 30, 30 ])
        expect(first["top"]).to eq(frame["top"])
        expect(second["top"]).to eq(first["bottom"])
        expect(second["bottom"]).to eq(frame["bottom"])
        expect_times_at_frame_edges(frame)
        next unless width == 375

        expect(page).to have_css(".timeline-task-duration", text: "10分", count: 2)
        expect(page).to have_css(".timeline-task-name", visible: :hidden, count: 2)
        expect_centered_label(".timeline-block:first-child .timeline-task-duration", first)
      end
    ensure
      window.resize_to(*original_size)
    end
  end

  it "時間枠を保存・変更すると自由時間と超過時間の表示が切り替わる" do
    user = FactoryBot.create(:user)
    FactoryBot.create(:task, user: user, planned_duration: 20)
    log_in(user)

    expect(page).to have_no_css(".timeline-frame")
    click_link "設定", href: edit_schedule_setting_path
    # 12時間表示では時・分の入力後に残る午前／午後欄をキー操作で補う。
    start_time = fill_in "はじめる時間", with: "07:00"
    start_time.send_keys("a") if start_time.value.to_s.empty?
    end_time = fill_in "終わる時間", with: "07:30"
    end_time.send_keys("a") if end_time.value.to_s.empty?
    expect(page).to have_field("はじめる時間", with: "07:00")
    expect(page).to have_field("終わる時間", with: "07:30")
    click_button "保存する"

    expect(page).to have_current_path(dashboard_path)
    expect(page).to have_css('.timeline-frame[style="--minutes: 30"]')
    expect(page).to have_css(".timeline-time-start", text: "7:00")
    expect(page).to have_css(".timeline-time-end", text: "7:30")
    expect(page).to have_css(".timeline-status", text: "自由時間：10分")

    within(".timeline-section") do
      click_link "変更", href: edit_schedule_setting_path
    end
    end_time = fill_in "終わる時間", with: "07:15"
    end_time.send_keys("a") if end_time.value.to_s.empty?
    expect(page).to have_field("はじめる時間", with: "07:00")
    expect(page).to have_field("終わる時間", with: "07:15")
    click_button "保存する"

    expect(page).to have_current_path(dashboard_path)
    expect(page).to have_css('.timeline-frame[style="--minutes: 15"]')
    expect(page).to have_css(".timeline-time-start", text: "7:00")
    expect(page).to have_css(".timeline-time-end", text: "7:15")
    expect(page).to have_css(".timeline-status-overflow", text: "予定時間オーバー：5分")
    expect(page).to have_no_text("自由時間：10分")
  end

  it "ログアウトして再ログインしても保存済みのタスクと時間枠を表示する" do
    user = FactoryBot.create(:user)
    FactoryBot.create(:task, user: user, name: "朝食", planned_duration: 10)
    FactoryBot.create(:schedule_setting, user: user, start_time: "07:00", end_time: "07:30")
    log_in(user)

    expect(page).to have_css(".dashboard-task", text: "朝食（10分）")
    expect(page).to have_css(".timeline-time-start", text: "7:00")
    expect(page).to have_css(".timeline-time-end", text: "7:30")

    click_button "ログアウト"
    expect(page).to have_current_path(new_session_path)
    log_in(user)

    expect(page).to have_css(".dashboard-task", text: "朝食（10分）")
    expect(page).to have_css(".timeline-time-start", text: "7:00")
    expect(page).to have_css(".timeline-time-end", text: "7:30")
  end
end
