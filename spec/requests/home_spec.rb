require "rails_helper"

RSpec.describe "Home" do
  it "returns a successful response for the TOP page" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("実際の氏名、学校名、その他の個人情報は入力せず、検証用のデータをご使用ください。")
  end
end
