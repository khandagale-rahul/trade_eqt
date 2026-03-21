class Plan < ApplicationRecord
  has_many :subscriptions, dependent: :restrict_with_error

  validates :name, :slug, presence: true
  validates :slug, uniqueness: true
  validates :max_strategies, :max_screeners, numericality: { only_integer: true }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:sort_order) }

  def self.free
    find_by!(slug: "free")
  end

  def unlimited_strategies?
    max_strategies == -1
  end

  def unlimited_screeners?
    max_screeners == -1
  end
end
