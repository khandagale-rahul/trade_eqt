class ApiConfigurationsController < ApplicationController
  require_non_admin
  before_action :set_api_configuration, only: %i[ edit update destroy ]

  def new
    @api_configuration = ApiConfiguration.new
  end

  def edit
  end

  def create
    @api_configuration = current_user.api_configurations.new(api_configuration_params)

    unless current_user.can_create_api_configuration?
      plan = current_user.current_plan
      flash.now[:alert] = "Broker connection limit reached. Your plan allows #{plan.max_api_configurations} broker #{"connection".pluralize(plan.max_api_configurations)}."
      return render :new, status: :unprocessable_content
    end

    if @api_configuration.save
      redirect_to settings_path(tab: "broker"), notice: "Broker connected successfully."
    else
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @api_configuration.update(api_configuration_params)
      redirect_to settings_path(tab: "broker"), notice: "Broker configuration updated successfully.", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @api_configuration.destroy!
    redirect_to settings_path(tab: "broker"), notice: "Broker configuration removed.", status: :see_other
  end

  private
    def set_api_configuration
      @api_configuration = current_user.api_configurations.find_by!(public_uid: params.expect(:id))
    end

    def api_configuration_params
      params.require(:api_configuration).permit(
        :api_name,
        :api_key,
        :api_secret
      )
    end
end
