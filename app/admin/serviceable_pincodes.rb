require "csv"

ActiveAdmin.register ServiceablePincode do
  menu parent: "Shipping & Serviceability", priority: 1
  permit_params :pincode, :city, :state, :serviceable, :cod_available, :courier_name,
                :min_delivery_days, :max_delivery_days, :shipping_charge_override

  index do
    selectable_column
    column :pincode
    column :city
    column :state
    column :serviceable
    column :cod_available
    column :courier_name
    column("ETA Days") { |p| "#{p.min_delivery_days}-#{p.max_delivery_days} days" }
    column :shipping_charge_override
    actions
  end

  filter :pincode
  filter :city
  filter :state
  filter :serviceable
  filter :cod_available

  action_item :import_csv, only: :index do
    link_to "Import Pincodes CSV", import_csv_admin_serviceable_pincodes_path
  end

  action_item :export_csv, only: :index do
    link_to "Export Pincodes CSV", export_csv_admin_serviceable_pincodes_path
  end

  collection_action :import_csv, method: :get do
    render inline: <<-ERB
      <h3>Import Serviceable Pincodes (CSV)</h3>
      <p>Headers: <code>pincode,city,state,serviceable,cod_available,courier_name,min_delivery_days,max_delivery_days,shipping_charge_override</code></p>
      <%= form_with url: do_import_csv_admin_serviceable_pincodes_path, multipart: true, method: :post do |f| %>
        <%= f.file_field :file, accept: ".csv", required: true %>
        <%= f.submit "Upload CSV" %>
      <% end %>
    ERB
  end

  collection_action :do_import_csv, method: :post do
    if params[:file].blank?
      redirect_to admin_serviceable_pincodes_path, alert: "Please upload a CSV file." and return
    end

    created = 0
    updated = 0
    CSV.foreach(params[:file].path, headers: true) do |row|
      pin = row["pincode"].to_s.strip
      next unless pin.match?(/\A[0-9]{6}\z/)

      rec = ServiceablePincode.find_or_initialize_by(pincode: pin)
      is_new = rec.new_record?
      rec.assign_attributes(
        city: row["city"],
        state: row["state"],
        serviceable: row["serviceable"].to_s.downcase != "false",
        cod_available: row["cod_available"].to_s.downcase != "false",
        courier_name: row["courier_name"],
        min_delivery_days: (row["min_delivery_days"].presence || 3).to_i,
        max_delivery_days: (row["max_delivery_days"].presence || 6).to_i,
        shipping_charge_override: row["shipping_charge_override"].presence,
        last_synced_at: Time.current
      )
      rec.save!
      is_new ? created += 1 : updated += 1
    end
    redirect_to admin_serviceable_pincodes_path, notice: "Pincodes imported: #{created} created, #{updated} updated."
  rescue => e
    redirect_to admin_serviceable_pincodes_path, alert: "Import failed: #{e.message}"
  end

  collection_action :export_csv, method: :get do
    csv_data = CSV.generate(headers: true) do |csv|
      csv << %w[pincode city state serviceable cod_available courier_name min_delivery_days max_delivery_days shipping_charge_override]
      ServiceablePincode.order(:pincode).find_each do |p|
        csv << [ p.pincode, p.city, p.state, p.serviceable, p.cod_available, p.courier_name, p.min_delivery_days, p.max_delivery_days, p.shipping_charge_override ]
      end
    end
    send_data csv_data, filename: "serviceable-pincodes-#{Date.current}.csv", type: "text/csv"
  end
end
