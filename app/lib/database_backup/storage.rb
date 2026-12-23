module DatabaseBackup
  # The S3 side: whole files in, whole files out.
  class Storage
    def initialize(client: Aws::S3::Client.new)
      @client = client
    end

    # Multipart for big files, with a checksum on every part.
    def upload(path, bucket:, key: KEY)
      Aws::S3::TransferManager.new(client: @client).upload_file(path.to_s, bucket: bucket, key: key)
    end

    # Streams the object to `path` (through `path.part`, so a failed download never leaves a truncated file) and
    # gives the file the object's Last-Modified time. With `newer_than`, S3 answers 304 when the object has not
    # changed since then and nothing is downloaded. Returns :downloaded or :not_modified.
    def download(path, bucket:, key: KEY, newer_than: nil)
      params = { bucket: bucket, key: key, response_target: "#{path}.part" }
      params[:if_modified_since] = newer_than if newer_than
      response = @client.get_object(**params)
      File.rename("#{path}.part", path)
      File.utime(response.last_modified, response.last_modified, path)
      :downloaded
    rescue Aws::S3::Errors::NotModified
      :not_modified
    ensure
      FileUtils.rm_f("#{path}.part")
    end
  end
end
