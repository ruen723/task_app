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

  context "整数文字列の型変換" do
    [
      [ :planned_duration, ("0" * 16) + "1" ],
      [ :planned_duration, ("0" * 15) + "12" ],
      [ :position, ("0" * 16) + "1" ],
      [ :position, ("0" * 15) + "12" ]
    ].each do |attribute, input|
      it "#{attribute} に #{input.inspect} を指定し、値が変わる場合は保存しない" do
        task = FactoryBot.build(:task, attribute => input)

        expect(task.save).to be false
        expect(task.errors.of_kind?(attribute, :invalid)).to be true
        expect(task).to be_new_record
      end
    end

    it "かかる時間が別の有効な値に変わる更新を拒否し、保存済みの値を維持する" do
      task = FactoryBot.create(:task, planned_duration: 10)

      expect(task.update(planned_duration: ("0" * 15) + "12")).to be false
      expect(task.errors.of_kind?(:planned_duration, :invalid)).to be true
      expect(task.reload.planned_duration).to eq(10)
    end

    [ "12", "0012", "+0012" ].each do |input|
      it "#{input.inspect} を両属性で受け付け、正確に保存する" do
        task = FactoryBot.build(:task, planned_duration: input, position: input)

        expect(task.save).to be true
        expect(task.reload).to have_attributes(planned_duration: 12, position: 12)
      end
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
