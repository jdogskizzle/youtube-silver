# Asks App Store Connect about the app before any slow build, so that a problem
# with the key or the app's record is reported in plain words.
require 'base64'
require 'json'
require 'net/http'
require 'openssl'

# The app's record was made with the Team ID at the end.
BUNDLE = "com.jdogskizzle.silver.#{ENV['TEAM_ID']}".freeze

def stop(message)
  puts "::error::#{message}"
  exit 1
end

missing = %w[TEAM_ID KEY_ID ISSUER_ID KEY].select { |name| ENV[name].to_s.strip.empty? }
unless missing.empty?
  puts "::warning::Not sending to TestFlight: no secret for #{missing.join(', ')}. See the README."
  exit
end
%w[TEAM_ID KEY_ID ISSUER_ID].each do |name|
  stop "The secret for #{name} has spaces or line breaks around it." if ENV[name] != ENV[name].strip
end

begin
  key = OpenSSL::PKey.read(ENV['KEY'])
rescue OpenSSL::PKey::PKeyError
  stop 'APP_STORE_CONNECT_KEY is not a complete .p8 file, from its BEGIN line to its END line.'
end

def encode(data) = Base64.urlsafe_encode64(data, padding: false)

now = Time.now.to_i
head = encode({ alg: 'ES256', kid: ENV['KEY_ID'], typ: 'JWT' }.to_json)
body = encode({ iss: ENV['ISSUER_ID'], iat: now, exp: now + 600, aud: 'appstoreconnect-v1' }.to_json)
der = key.sign('SHA256', "#{head}.#{body}")
raw = OpenSSL::ASN1.decode(der).value.map { |part| part.value.to_s(2).rjust(32, "\0") }.join
TOKEN = "#{head}.#{body}.#{encode(raw)}"

def get(path)
  uri = URI("https://api.appstoreconnect.apple.com/v1/#{path}")
  reply = Net::HTTP.get_response(uri, { 'Authorization' => "Bearer #{TOKEN}" })
  data = JSON.parse(reply.body)
  return data['data'] if reply.is_a?(Net::HTTPSuccess)

  reasons = (data['errors'] || []).map { |error| "#{error['code']}: #{error['detail']}" }.join(' ')
  stop "App Store Connect refused the key (#{reply.code}). #{reasons}"
end

apps = get('apps?limit=200')
puts "The key can see #{apps.length} app(s)."
app = apps.find { |item| item['attributes']['bundleId'] == BUNDLE }
unless app
  ids = get("bundleIds?filter[identifier]=#{BUNDLE}&limit=200")
  registered = ids.find { |item| item['attributes']['identifier'] == BUNDLE }
  puts "Bundle IDs of those apps: #{apps.map { |item| item['attributes']['bundleId'] }.join(', ')}"
  stop registered ? "#{BUNDLE} is registered, but no app in App Store Connect uses it yet." \
                  : "#{BUNDLE} is not registered in this developer account."
end
puts "Found the app: #{app['attributes']['name']}"
platforms = get("apps/#{app['id']}/appStoreVersions?limit=50").map { |item| item['attributes']['platform'] }.uniq
puts "Platforms: #{platforms.join(', ')}"
stop 'The app has no iOS version in App Store Connect.' unless platforms.include?('IOS')
groups = get("apps/#{app['id']}/betaGroups?limit=50").map { |item| item['attributes'] }
unless groups.any? { |group| group['isInternalGroup'] && group['hasAccessToAllBuilds'] }
  puts '::warning::No internal TestFlight group gets builds automatically, so each must be added to one by hand.'
end
File.write(ENV['GITHUB_OUTPUT'], "ready=true\n", mode: 'a')
