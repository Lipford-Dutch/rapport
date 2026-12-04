class PacksController < ApplicationController
  before_action :require_owner

  def index
    @installed_packs = InstalledPack.ordered.to_a
    @installed_by_name = @installed_packs.index_by(&:name)
    @available_packs = Rapport::Packs::Catalog.available
    @all_pipelines = Pipeline.ordered.includes(:stages).to_a
    @open_deal_counts = Deal.open.group(:pipeline_id).count
  end

  def install
    pack = Rapport::Packs::Catalog.find(params[:name])
    unless pack
      redirect_to packs_path, alert: "Pack not found."
      return
    end

    sample = params[:sample] == "1"
    result = Rapport::Packs::Installer.install(pack.dir, sample: sample, owner: Current.user, primary: params[:primary] == "1")
    if result.success?
      msg = result.unchanged? ? "#{pack.name} #{pack.version} is already installed." : "Installed #{pack.name} #{pack.version}."
      redirect_to packs_path, notice: msg
    else
      redirect_to packs_path, alert: result.errors.join("; ")
    end
  end
end
