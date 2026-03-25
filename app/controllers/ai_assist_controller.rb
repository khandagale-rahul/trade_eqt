class AiAssistController < ApplicationController
  def generate_prompt
    description = params[:description].to_s.strip
    rule_type   = params[:rule_type].to_s

    if description.blank?
      return render json: { error: "Please describe your strategy before generating the prompt." },
                    status: :unprocessable_entity
    end

    if description.length > 2000
      return render json: { error: "Description is too long (maximum 2000 characters)." },
                    status: :unprocessable_entity
    end

    unless %w[screener entry exit].include?(rule_type)
      return render json: { error: "Invalid rule type." }, status: :unprocessable_entity
    end

    prompt = AiAssist::PromptGenerator.call(description: description, rule_type: rule_type)
    render json: { prompt: prompt }
  end
end
