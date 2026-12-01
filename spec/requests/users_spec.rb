require "rails_helper"

RSpec.describe "ユーザー登録" do
  let(:password) { "a" * 15 }
  let(:attributes) do
    { username: "  Morning_User  ", password: password, password_confirmation: password }
  end

  it "TOPページから登録フォームを表示できる" do
    get root_path
    expect(response.body).to include(new_user_path)

    get new_user_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('autocomplete="new-password"')
    expect(response.body).to include("実際の氏名、学校名、その他の個人情報は入力せず、検証用のデータをご使用ください。")
  end

  it "パスワードをハッシュ化し、認証済みのダッシュボードに初期時間枠を表示する" do
    expect { post users_path, params: { user: attributes } }
      .to change(User, :count).by(1).and change(Session, :count).by(1)
      .and change(ScheduleSetting, :count).by(1)

    user = User.find_by!(username: "Morning_User")
    expect(user.password_digest).not_to eq(password)
    expect(user.authenticate(password)).to eq(user)
    expect(user.sessions.count).to eq(1)
    setting = user.schedule_setting
    expect(setting.start_time.strftime("%H:%M")).to eq("07:00")
    expect(setting.end_time.strftime("%H:%M")).to eq("08:00")
    expect(response.cookies["session_id"]).to be_present
    expect(response).to redirect_to(dashboard_path)

    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("朝のスケジュール")
    page = Nokogiri::HTML(response.body)
    expect(page.at_css(".timeline-time-start").text).to eq("7:00")
    expect(page.at_css(".timeline-time-end").text).to eq("8:00")
    minutes = page.css(".dashboard-summary dt").to_h { |label| [ label.text, label.next_element.text ] }
    expect(minutes).to include("使える時間" => "60分", "自由時間" => "未計画")

    cookies["session_id"] = "#{cookies["session_id"]}tampered"
    get dashboard_path
    expect(response).to redirect_to(new_session_path)
  end

  it "同じユーザー名を拒否し、大文字小文字が異なる名前を許可する" do
    post users_path, params: { user: attributes }
    expect(response).to redirect_to(dashboard_path)

    expect { post users_path, params: { user: attributes } }
      .not_to change(User, :count)
    expect(response).to have_http_status(422)
    expect(response.body).to include("ユーザー名を使用できません")

    expect { post users_path, params: { user: attributes.merge(username: "morning_user") } }
      .to change(User, :count).by(1)
    expect(response).to redirect_to(dashboard_path)
  end

  it "DBが重複を拒否した場合、登録データを増やさず一般的なエラーを表示する" do
    User.create!(attributes)
    duplicate_user = User.new(attributes)
    allow(User).to receive(:new).and_return(duplicate_user)
    # 競合時と同様に、モデルの検証で止めず実際のDBに保存を試みる。
    allow(duplicate_user).to receive(:save) do
      duplicate_user.save!(validate: false)
    end

    expect { post users_path, params: { user: attributes } }
      .to change(User, :count).by(0).and change(Session, :count).by(0)
      .and change(ScheduleSetting, :count).by(0)
    expect(response).to have_http_status(422)
    expect(response.body).to include("登録できませんでした。入力内容を確認してください。")
  end

  it "時間枠の保存に失敗した場合は登録を取り消し、認証Cookieを発行しない" do
    allow_any_instance_of(User).to receive(:create_schedule_setting!) do |user|
      expect(User.exists?(id: user.id)).to be(true)
      raise ActiveRecord::RecordNotUnique, "schedule setting write failed"
    end

    expect { post users_path, params: { user: attributes } }
      .to raise_error(ActiveRecord::RecordNotUnique, "schedule setting write failed")
    expect(User.find_by(username: "Morning_User")).to be_nil
    expect(ScheduleSetting.count).to eq(0)
    expect(Session.count).to eq(0)
    expect(cookies["session_id"]).to be_nil
  end

  it "セッション保存に失敗した場合は登録と時間枠を取り消し、認証Cookieを発行しない" do
    allow_any_instance_of(UsersController).to receive(:create_session_for) do |_controller, user|
      expect(User.exists?(id: user.id)).to be(true)
      expect(ScheduleSetting.exists?(user_id: user.id)).to be(true)
      raise ActiveRecord::RecordNotUnique, "session write failed"
    end

    expect { post users_path, params: { user: attributes } }
      .to raise_error(ActiveRecord::RecordNotUnique, "session write failed")
    expect(User.find_by(username: "Morning_User")).to be_nil
    expect(ScheduleSetting.count).to eq(0)
    expect(Session.count).to eq(0)
    expect(cookies["session_id"]).to be_nil
  end

  it "有効化した本番では公開IPを登録専用のカウンターに使う" do
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("RATE_LIMIT_USE_RAILWAY_CLIENT_IP").and_return("1")
    allow(Rails.cache).to receive(:increment).and_return(1)

    post users_path, params: { user: attributes.merge(username: "!") }, headers: { "X-Real-IP" => "192.0.2.10" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(Rails.cache).to have_received(:increment).with("rate-limit:users:192.0.2.10", 1, expires_in: 3.minutes).once
  end

  it "短時間に同じ送信元から登録が繰り返された場合はHTTP 429を返す" do
    cache = ActiveSupport::Cache::MemoryStore.new
    allow(Rails.cache).to receive(:increment) do |key, amount, **options|
      cache.increment(key, amount, **options)
    end
    invalid_attributes = attributes.merge(username: "!")

    10.times do
      post users_path, params: { user: invalid_attributes }
      expect(response).to have_http_status(422)
    end

    expect { post users_path, params: { user: attributes } }
      .to change(User, :count).by(0).and change(Session, :count).by(0)
    expect(response).to have_http_status(:too_many_requests)
  end

  {
    "文字と空白が混じる" => " " + ("あ" * 23) + "  ",
    "空白だけの" => " " * 72
  }.each do |description, password_at_limit|
    it "#{description}72バイトのパスワードを正規化せず登録できる" do
      post users_path, params: {
        user: attributes.merge(password: password_at_limit, password_confirmation: password_at_limit)
      }

      expect(response).to redirect_to(dashboard_path)
      user = User.find_by!(username: "Morning_User")
      expect(user.authenticate(password_at_limit)).to eq(user)
      expect(user.authenticate(password_at_limit.strip)).to be(false)
    end
  end

  {
    "ユーザー名に許可されない文字がある" => [
      { username: "朝の支度" }, "ユーザー名は不正な値です"
    ],
    "パスワードが14文字である" => [
      { password: "a" * 14, password_confirmation: "a" * 14 }, "パスワードは15文字以上で入力してください"
    ],
    "パスワードが73バイトである" => [
      { password: ("あ" * 24) + "a", password_confirmation: ("あ" * 24) + "a" }, "パスワードは72バイト以内で入力してください"
    ],
    "空白だけのパスワードが73バイトである" => [
      { password: " " * 73, password_confirmation: " " * 73 }, "パスワードは72バイト以内で入力してください"
    ],
    "確認入力が一致しない" => [
      { password_confirmation: "wrong" }, "パスワード（確認）とパスワードの入力が一致しません"
    ],
    "確認入力がない" => [
      { password_confirmation: nil }, "パスワード（確認）は1文字以上で入力してください"
    ]
  }.each do |description, (overrides, message)|
    it "#{description}場合、登録せずにフォームを再表示する" do
      submitted = attributes.merge(overrides)
      expect { post users_path, params: { user: submitted } }
        .to change(User, :count).by(0).and change(Session, :count).by(0)

      expect(response).to have_http_status(422)
      expect(response.body).to include("入力内容を確認してください")
      expect(response.body).to include(message)
      form = Nokogiri::HTML(response.body)
      expect(form.at_css("#user_password")["value"].to_s).to eq("")
      expect(form.at_css("#user_password_confirmation")["value"].to_s).to eq("")
    end
  end
end
