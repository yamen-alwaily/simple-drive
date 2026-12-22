module V1
  class BlobsController < ApplicationController
    rescue_from ActionDispatch::Http::Parameters::ParseError, with: :render_invalid_input
    rescue_from Blobs::InvalidInputError, with: :render_invalid_input
    rescue_from Blobs::DuplicateBlobError, with: :render_conflict
    rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
    rescue_from "Storage::NotFoundError", with: :render_not_found
    rescue_from "Storage::StorageError", with: :render_storage_error
    rescue_from "Storage::ConfigurationError", with: :render_storage_error

    def create
      payload = request.request_parameters
      blob, encoded_data = Blobs::StoreService.call(id: payload["id"], data: payload["data"])

      render json: blob.as_api_json(encoded_data), status: :created
    end

    def show
      blob, encoded_data = Blobs::RetrieveService.call(id: params[:id])

      render json: blob.as_api_json(encoded_data), status: :ok
    end

    private

    def render_invalid_input(exception)
      render json: { error: exception.message }, status: :unprocessable_content
    end

    def render_conflict(exception)
      render json: { error: exception.message }, status: :conflict
    end

    def render_not_found(_exception)
      render json: { error: "Blob not found" }, status: :not_found
    end

    def render_storage_error(exception)
      render json: { error: exception.message }, status: :bad_gateway
    end
  end
end
