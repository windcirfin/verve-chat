# frozen_string_literal: true

require 'rails_helper'

RSpec.describe VerveChatResendAuthDelivery do
  let(:delivery) { described_class.new }
  let(:message) do
    Mail.new do
      to 'agent@example.test'
      subject 'Chatwoot invitation'
      text_part { body 'Setup link from Devise' }
      html_part do
        content_type 'text/html; charset=UTF-8'
        body '<p>Setup link from Devise</p>'
      end
    end
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CHATWOOT_RESEND_API_KEY').and_return('re_example')
    allow(ENV).to receive(:[]).with('MAILER_SENDER_EMAIL').and_return('Verve Chat <chat@example.test>')
  end

  it 'passes both rendered parts to the Resend HTTPS endpoint' do
    expect(delivery).to receive(:post) do |request|
      expect(request.path).to eq('/emails')
      expect(request['Authorization']).to eq('Bearer re_example')
      expect(JSON.parse(request.body)).to include(
        'from' => 'Verve Chat <chat@example.test>',
        'to' => ['agent@example.test'],
        'subject' => 'Chatwoot invitation',
        'text' => 'Setup link from Devise',
        'html' => '<p>Setup link from Devise</p>'
      )
      Net::HTTPOK.new('1.1', '200', 'OK')
    end
    delivery.deliver!(message)
  end

  it 'raises a sanitized error when Resend rejects a message' do
    error_response = Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized')
    allow(delivery).to receive(:post).and_return(error_response)
    expect { delivery.deliver!(message) }.to raise_error(described_class::DeliveryError, 'Resend account email failed (HTTP 401)')
  end

  it 'uses the adapter on the existing Devise confirmation and reset mailers' do
    user = create(:user)
    expect(Devise::Mailer.confirmation_instructions(user, 'fixture-only').delivery_method).to be_a(described_class)
    expect(Devise::Mailer.reset_password_instructions(user, 'fixture-only').delivery_method).to be_a(described_class)
  end

  it 'retains normal delivery when the setting is absent' do
    allow(ENV).to receive(:[]).with('CHATWOOT_RESEND_API_KEY').and_return(nil)
    user = create(:user)
    expect(Devise::Mailer.reset_password_instructions(user, 'fixture-only').delivery_method).not_to be_a(described_class)
  end
end
