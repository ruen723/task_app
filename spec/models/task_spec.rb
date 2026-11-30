require "rails_helper"

RSpec.describe Task do
  it "有効なタスクを保存し、所有者から取得できる" do
    task = FactoryBot.create(:task)
    owner = task.user

    expect(task.reload.user).to eq(owner)
    expect(owner.tasks).to include(task)
  end

  it "所有者を必須とする" do
    task = FactoryBot.build(:task, user: nil)

    expect(task).not_to be_valid
    expect(task.errors[:user]).to be_present
  end

  it "50文字の名前を受け付ける" do
    expect(FactoryBot.build(:task, name: "あ" * 50)).to be_valid
  end

  [ nil, "", " " ].each do |name|
    it "名前が #{name.inspect} の場合に拒否する" do
      task = FactoryBot.build(:task, name: name)

      expect(task).not_to be_valid
      expect(task.errors.of_kind?(:name, :blank)).to be true
    end
  end

  it "51文字の名前を拒否する" do
    task = FactoryBot.build(:task, name: "あ" * 51)

    expect(task).not_to be_valid
    expect(task.errors.of_kind?(:name, :too_long)).to be true
  end

  [ 1, 1440 ].each do |duration|
    it "予定所要時間が #{duration} 分の場合に受け付ける" do
      expect(FactoryBot.build(:task, planned_duration: duration)).to be_valid
    end
  end

  [ nil, 0, -1, 1441, 1.5 ].each do |duration|
    it "予定所要時間が #{duration.inspect} の場合に拒否する" do
      task = FactoryBot.build(:task, planned_duration: duration)

      expect(task).not_to be_valid
      expect(task.errors[:planned_duration]).to be_present
    end
  end

  [ nil, 0, -1, 1.5 ].each do |position|
    it "順序が #{position.inspect} の場合に拒否する" do
      task = FactoryBot.build(:task, position: position)

      expect(task).not_to be_valid
      expect(task.errors[:position]).to be_present
    end
  end

  context "データベース制約" do
    let(:user) { FactoryBot.create(:user) }
    let(:task_attributes) { { user_id: user.id, name: "朝食", planned_duration: 10, position: 1 } }

    it "同じユーザーの同じ順序を拒否する" do
      Task.create!(task_attributes)

      expect { Task.insert_all!([ task_attributes ]) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "順序がNULLの行を拒否する" do
      expect do
        Task.insert_all!([ task_attributes.merge(position: nil) ])
      end.to raise_error(ActiveRecord::NotNullViolation)
    end

    it "存在しないユーザーに紐づく行を拒否する" do
      expect do
        Task.insert_all!([ task_attributes.merge(user_id: User.maximum(:id) + 1) ])
      end.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end
end
