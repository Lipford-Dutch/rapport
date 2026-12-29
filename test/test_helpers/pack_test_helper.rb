module PackTestHelper
  def clear_pack_tables!(schedules: false)
    DealStageChange.delete_all
    Deal.delete_all
    Stage.delete_all
    Pipeline.delete_all
    CustomField.delete_all
    SavedView.delete_all
    MessageTemplate.delete_all
    if schedules
      Task.where.not(schedule_run_id: nil).delete_all
      ScheduleRun.delete_all
      TaskSchedule.delete_all
    end
    InstalledPack.delete_all
    Current.clear_custom_fields_cache
  end
end
