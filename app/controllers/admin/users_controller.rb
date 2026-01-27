module Admin
  class UsersController < ApplicationController
    require_admin
    before_action :set_user, only: %i[edit update deactivate activate]

    def index
      @users = User.where(admin: false).order(created_at: :desc)
    end

    def new
      @user = User.new
    end

    def create
      @user = User.new(user_params)

      if @user.save
        redirect_to admin_users_path, notice: "User was successfully created."
      else
        render :new, status: :unprocessable_content
      end
    end

    def edit
    end

    def update
      update_params = user_params
      update_params = update_params.except(:password, :password_confirmation) if update_params[:password].blank?

      if @user.update(update_params)
        redirect_to admin_users_path, notice: "User was successfully updated."
      else
        render :edit, status: :unprocessable_content
      end
    end

    def deactivate
      if @user.update(active: false)
        redirect_to admin_users_path, notice: "User was deactivated."
      else
        redirect_to admin_users_path, alert: @user.errors.full_messages.join(", ")
      end
    end

    def activate
      @user.update!(active: true)
      redirect_to admin_users_path, notice: "User was activated."
    end

    private

    def set_user
      @user = User.where(admin: false).find(params[:id])
    end

    def user_params
      params.require(:user).permit(:full_name, :email_address, :password, :password_confirmation)
    end
  end
end
