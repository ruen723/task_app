require "rails_helper"

RSpec.describe "ログインとログアウト" do
  include ActiveSupport::Testing::TimeHelpers

  let(:password) { "  morning-plan-123  " }
  let(:user) { FactoryBot.create(:user, username: "Morning_01", password: password) }
  let(:credentials) { { username: user.username, password: password } }

  it "未認証でもTOP、登録、ログイン、ヘルスチェックにアクセスできる" do
    get root_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(new_session_path)
    expect(response.body).not_to include("ログアウト")

    [ new_user_path, new_session_path, rails_health_check_path ].each do |path|
      get path
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("ログアウト")
    end
  end

  it "ユーザー名の前後の空白を除去し、新しいセッションで認証状態を復元する" do
    login_params = credentials.merge(username: "  #{user.username}  ")

    expect { post session_path, params: login_params }.to change(Session, :count).by(1)
    expect(Session.last.user).to eq(user)
    expect(response.cookies["session_id"]).to be_present
    expect(response).to redirect_to(dashboard_path)

    follow_redirect!
    expect(response.body).to include("朝のスケジュール", "ログアウト")
    page = Nokogiri::HTML(response.body)
    forms = page.css("form").select { |form| form.at_css("button")&.text == "ログアウト" }
    expect(forms.size).to eq(1)
    expect(forms.first.ancestors("header.site-header")).not_to be_empty
    expect(forms.first["action"]).to eq(session_path)
    expect(forms.first.at_css('input[name="_method"]')&.[]("value")).to eq("delete")
  end

  {
    "存在しないユーザー名" => { username: "Unknown_01" },
    "大文字と小文字が異なるユーザー名" => { username: "morning_01" },
    "前後の空白を除去したパスワード" => { password: "morning-plan-123" },
    "誤ったパスワード" => { password: "wrong-password" }
  }.each do |description, overrides|
    it "#{description}を同じメッセージで拒否し、パスワードを再表示しない" do
      login_params = credentials.merge(overrides)

      expect { post session_path, params: login_params }.not_to change(Session, :count)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("ユーザー名またはパスワードが正しくありません。")
      expect(Nokogiri::HTML(response.body).at_css("#password")["value"].to_s).to eq("")
      expect(cookies["session_id"]).to be_nil
    end
  end

  it "有効な72バイトのパスワードに1バイト足した入力を認証前に拒否する" do
    password_at_limit = "a" * 72
    account = FactoryBot.create(:user, password: password_at_limit)
    expect(User).not_to receive(:authenticate_by)

    expect do
      post session_path, params: { username: account.username, password: password_at_limit + "a" }
    end.not_to change(Session, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("ユーザー名またはパスワードが正しくありません。")
  end

  it "認証済みのログイン要求では同じセッションを維持してダッシュボードへ戻す" do
    post session_path, params: credentials
    original_cookie = cookies["session_id"]

    get new_session_path
    expect(response).to redirect_to(dashboard_path)

    expect { post session_path, params: credentials }.not_to change(Session, :count)
    expect(response).to redirect_to(dashboard_path)
    expect(cookies["session_id"]).to eq(original_cookie)
  end

  it "有効なDBセッションがあっても、改変した署名付きCookieを拒否する" do
    post session_path, params: credentials
    expect(response).to redirect_to(dashboard_path)
    session = user.sessions.sole
    original_cookie = cookies["session_id"]
    expect(original_cookie.present?).to be true

    get dashboard_path
    expect(response).to have_http_status(:ok)

    modified_cookie = original_cookie.sub(/\A./) { |character| character == "A" ? "B" : "A" }
    expect(modified_cookie != original_cookie).to be true
    cookies["session_id"] = modified_cookie
    get dashboard_path

    expect(request.cookies["session_id"] == modified_cookie).to be true
    expect(response).to redirect_to(new_session_path)
    expect(Session.exists?(session.id)).to be true
  end

  context "ログイン時のRailsセッション" do
    around do |example|
      original = SessionsController.allow_forgery_protection
      SessionsController.allow_forgery_protection = true
      example.run
    ensure
      SessionsController.allow_forgery_protection = original
    end

    it "ログイン成功時に認証前のCSRF状態を破棄する" do
      get new_session_path
      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      token = page.at_css("form[action='#{session_path}'] input[name='authenticity_token']")&.[]("value")
      expect(token.present?).to be true
      expect(request.session[:_csrf_token].present?).to be true

      post session_path, params: credentials.merge(authenticity_token: token)

      expect(response).to redirect_to(dashboard_path)
      expect(request.session[:_csrf_token].nil?).to be true
    end
  end

  it "ログアウトで現在のセッションだけを削除し、旧Cookieの再利用を拒否する" do
    other_session = user.sessions.create!
    post session_path, params: credentials
    current_session = user.sessions.where.not(id: other_session.id).sole
    old_cookie = cookies["session_id"]

    delete session_path

    expect(response).to redirect_to(new_session_path)
    expect(Session.exists?(current_session.id)).to be(false)
    expect(Session.exists?(other_session.id)).to be(true)
    expect(cookies["session_id"]).to be_blank

    follow_redirect!
    expect(response).to have_http_status(:ok)

    cookies["session_id"] = old_cookie
    get dashboard_path
    expect(response).to redirect_to(new_session_path)
  end

  it "未認証のログアウト要求をログイン画面へ案内する" do
    delete session_path

    expect(response).to redirect_to(new_session_path)
  end

  it "有効化した本番では正規化した公開IPを使い、不正な値を同じ枠にまとめる" do
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("RATE_LIMIT_USE_RAILWAY_CLIENT_IP").and_return("1")
    seen_keys = []
    allow(Rails.cache).to receive(:increment) do |key, _amount, **_options|
      seen_keys << key
      1
    end

    valid = [ "192.0.2.10", "::ffff:192.0.2.10", "2001:0DB8:0:0:0:0:0:1", "2001:db8::1" ]
    invalid = [ nil, "", "unknown", "192.0.2.10, 192.0.2.11", "192.0.2.10/24", "192.0.2.10:443", "fe80::1%eth0" ]
    (valid + invalid).each do |address|
      headers = address.nil? ? {} : { "X-Real-IP" => address }
      post session_path, params: credentials.merge(password: "wrong-password"), headers: headers
      expect(response).to have_http_status(:unprocessable_content)
    end

    expect(seen_keys).to eq(
      [ "rate-limit:sessions:192.0.2.10" ] * 2 +
      [ "rate-limit:sessions:2001:db8::1" ] * 2 +
      [ "rate-limit:sessions:invalid-railway-client-ip" ] * invalid.size
    )
  end

  it "本番以外または変数が未設定・無効の場合はRailsのIP判定を使う" do
    allow(ENV).to receive(:[]).and_call_original
    allow(Rails.cache).to receive(:increment).and_return(1)

    [ [ true, nil ], [ true, "0" ], [ false, "1" ] ].each do |production, setting|
      allow(Rails.env).to receive(:production?).and_return(production)
      allow(ENV).to receive(:[]).with("RATE_LIMIT_USE_RAILWAY_CLIENT_IP").and_return(setting)
      post session_path, params: credentials.merge(password: "wrong-password"),
        headers: { "X-Real-IP" => "192.0.2.11" }, env: { "REMOTE_ADDR" => "192.0.2.10" }
      expect(response).to have_http_status(:unprocessable_content)
    end

    expect(Rails.cache).to have_received(:increment)
      .with("rate-limit:sessions:192.0.2.10", 1, expires_in: 3.minutes).exactly(3).times
  end

  it "3分間の11回目の試行を送信元IPごとに制限する" do
    cache = ActiveSupport::Cache::MemoryStore.new
    allow(Rails.cache).to receive(:increment) do |key, amount, **options|
      cache.increment(key, amount, **options)
    end

    travel_to Time.current do
      invalid_credentials = credentials.merge(password: "wrong-password")
      10.times do
        post session_path, params: invalid_credentials
        expect(response).to have_http_status(:unprocessable_content)
      end

      expect { post session_path, params: credentials }.not_to change(Session, :count)
      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to include("時間をおいてからもう一度お試しください")

      post session_path, params: invalid_credentials, env: { "REMOTE_ADDR" => "192.0.2.10" }
      expect(response).to have_http_status(:unprocessable_content)

      travel 3.minutes + 1.second
      post session_path, params: credentials
      expect(response).to redirect_to(dashboard_path)
    end
  end
end
