class Orders::EntryExecutionJob < Orders::BaseExecutionJob
  private

  def order_creator
    Orders::EntryOrderCreator
  end
end
