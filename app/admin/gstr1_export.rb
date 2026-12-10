ActiveAdmin.register_page "Gstr1 Export" do
  menu parent: "Payments & Finance", priority: 20, label: "GSTR-1 Export"

  content title: "GSTR-1 Export" do
    month = (Date.strptime(params[:month].to_s, "%Y-%m") rescue Date.current.prev_month)

    panel "Choose month" do
      render inline: <<-ERB, locals: { month: month }
        <%= form_with url: admin_gstr1_export_path, method: :get do %>
          <input type="month" name="month" value="<%= month.strftime('%Y-%m') %>" required>
          <input type="submit" value="Show">
        <% end %>
      ERB
    end

    panel "Download working files for #{month.strftime('%B %Y')}" do
      para "Built from tax invoices issued (at dispatch) and credit notes dated in this month. Review before filing."
      ul do
        {
          "b2b" => "B2B invoices (4A)",
          "b2cl" => "B2C Large invoices (5A)",
          "b2cs" => "B2C Small summary (7)",
          "hsn" => "HSN summary (12)",
          "credit_notes" => "Credit notes (9B / B2CS adjustment)"
        }.each do |key, label|
          li link_to(label, admin_gstr1_export_download_path(month: month.strftime("%Y-%m"), report: key))
        end
      end
    end
  end

  page_action :download, method: :get do
    month = Date.strptime(params[:month].to_s, "%Y-%m")
    report = params[:report].to_s
    data = Gstr1ExportService.new(month).csv(report)
    AuditLog.record!(action: "gstr1_export", resource: BusinessSetting.current, actor: current_admin_user,
                     after_data: { month: params[:month], report: report })
    send_data data, filename: "gstr1-#{report}-#{params[:month]}.csv", type: "text/csv"
  rescue ArgumentError, Date::Error => e
    redirect_to admin_gstr1_export_path, alert: "Could not build the export: #{e.message}"
  end
end
