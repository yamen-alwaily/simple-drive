Rails.application.routes.draw do
  post "/v1/blobs", to: "v1/blobs#create"
  get "/v1/blobs/*id", to: "v1/blobs#show", format: false
end
