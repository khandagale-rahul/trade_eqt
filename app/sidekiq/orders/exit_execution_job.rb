class Orders::ExitExecutionJob < Orders::BaseExecutionJob
  private

  def order_creator
    Orders::ExitOrderCreator
  end
end
