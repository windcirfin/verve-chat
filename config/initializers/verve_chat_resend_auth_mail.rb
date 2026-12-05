# frozen_string_literal: true

require 'json'
require 'net/http'
require 'openssl'
require 'uri'

# Mail delivery adapter for account confirmations (including agent invites)
# and password resets. Keep Devise in charge of templates and token generation.
class VerveChatResendAuthDelivery
  class DeliveryError < StandardError; end

  ENDPOINT = URI('https://api.resend.com/emails').freeze
  attr_accessor :settings

  def initialize(settings = {})
    @settings = settings
  end

  def deliver!(message)
    api_key = ENV['CHATWOOT_RESEND_API_KEY'].to_s.strip
    sender = ENV['MAILER_SENDER_EMAIL'].to_s.strip
    raise DeliveryError, 'Resend account email: missing API key or MAILER_SENDER_EMAIL' if api_key.empty? || sender.empty?

    request = Net::HTTP::Post.new(ENDPOINT.request_uri)
    request['Authorization'] = "Bearer #{api_key}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(payload(message, sender))
    response = post(request)
    # No response body, email content, credentials or reset links in errors.
    return response if response.is_a?(Net::HTTPSuccess)

    raise DeliveryError, "Resend account email failed (HTTP #{response.code})"
  rescue IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise DeliveryError, "Resend account email transport failed (#{e.class})", cause: nil
  end

  private

  def payload(message, sender)
    recipients = Array(message.to)
    if recipients.length != 1 || Array(message.cc).any? || Array(message.bcc).any? || message.attachments.any?
      raise DeliveryError, 'Resend account email expects one direct recipient and no attachments'
    end

    body = { from: sender, to: recipients, subject: message.subject }
    body[:reply_to] = message.reply_to if Array(message.reply_to).any?
    if message.multipart?
      body[:html] = message.html_part.decoded if message.html_part
      body[:text] = message.text_part.decoded if message.text_part
    else
      case message.mime_type
      when 'text/html' then body[:html] = message.body.decoded
      when 'text/plain' then body[:text] = message.body.decoded
      end
    end
    raise DeliveryError, 'Resend account email has no supported message body' unless %i[html text].any? { |key| !body[key].to_s.strip.empty? }

    body
  end

  def post(request)
    http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
    http.use_ssl = true
    http.verify_mode = OpenSSL::SSL::VERIFY_PEER
    http.open_timeout = 5
    http.read_timeout = 10
    http.write_timeout = 10
    http.max_retries = 0
    http.request(request)
  end
end

module VerveChatResendAuthRouting
  def self.included(mailer)
    mailer.after_action :use_resend_for_account_mail, only: %i[confirmation_instructions reset_password_instructions]
  end

  private

  def use_resend_for_account_mail
    return if ENV['CHATWOOT_RESEND_API_KEY'].to_s.strip.empty?

    mail.delivery_method(VerveChatResendAuthDelivery)
  end
end

Rails.application.config.to_prepare do
  mailer = Devise::Mailer
  mailer.include(VerveChatResendAuthRouting) unless mailer < VerveChatResendAuthRouting
end
