# Writes a member's tasks as an iCalendar document (RFC 5545): one VEVENT per
# task (timed in the workspace time zone when it has a time of day, otherwise
# all-day), with a UID that stays the same for the task's whole life so
# calendar apps update an event rather than add another.
class TaskCalendar
  PRODUCT_ID = "-//rapport//Tasks//EN".freeze
  LINE_LIMIT = 75 # octets, before folding (RFC 5545 §3.1)
  TIMED_DURATION = 30.minutes

  def initialize(user, tasks, url_options: nil, now: Time.current, time_zone: Time.zone)
    @user = user
    @tasks = tasks
    @url_options = url_options
    @now = now
    @time_zone = time_zone
  end

  def to_ics
    lines = [
      "BEGIN:VCALENDAR",
      "VERSION:2.0",
      "PRODID:#{PRODUCT_ID}",
      "CALSCALE:GREGORIAN",
      "METHOD:PUBLISH",
      "X-WR-CALNAME:#{escape("rapport tasks: #{@user.name}")}",
      "X-WR-TIMEZONE:#{tzid}",
      "X-PUBLISHED-TTL:PT1H",
      "REFRESH-INTERVAL;VALUE=DURATION:PT1H"
    ]
    @tasks.each { |task| lines.concat(event_lines(task)) }
    lines << "END:VCALENDAR"
    lines.map { |line| fold(line) }.join("\r\n") + "\r\n"
  end

  private
    def event_lines(task)
      about = task.subject && subject_summary(task.subject)
      description = [
        task.notes.presence,
        ("About: #{about}" if about),
        ("Open: #{task_url}" if task_url)
      ].compact.join("\n\n")

      lines = [
        "BEGIN:VEVENT",
        "UID:rapport-task-#{task.id}@rapport",
        "DTSTAMP:#{utc_stamp(task.updated_at || @now)}",
        "LAST-MODIFIED:#{utc_stamp(task.updated_at || @now)}",
        *timing_lines(task),
        "SUMMARY:#{escape(about ? "#{task.title} (#{about})" : task.title)}",
        "TRANSP:TRANSPARENT"
      ]
      lines << "DESCRIPTION:#{escape(description)}" if description.present?
      lines << "URL:#{task_url}" if task_url
      lines << "END:VEVENT"
    end

    def timing_lines(task)
      if (start_time = task.due_at_in_zone(@time_zone))
        end_time = start_time + TIMED_DURATION
        [
          "DTSTART;TZID=#{tzid}:#{start_time.strftime('%Y%m%dT%H%M%S')}",
          "DTEND;TZID=#{tzid}:#{end_time.strftime('%Y%m%dT%H%M%S')}"
        ]
      else
        [
          "DTSTART;VALUE=DATE:#{task.due_on.strftime('%Y%m%d')}",
          "DTEND;VALUE=DATE:#{(task.due_on + 1).strftime('%Y%m%d')}"
        ]
      end
    end

    def tzid
      @time_zone.tzinfo.identifier
    end

    def subject_summary(subject)
      case subject
      when Contact then subject.full_name
      when Company, Deal then subject.name
      end
    end

    def task_url
      return nil unless @url_options

      @task_url ||= Rails.application.routes.url_helpers.tasks_url(**@url_options)
    end

    def utc_stamp(time)
      time.utc.strftime("%Y%m%dT%H%M%SZ")
    end

    # TEXT values escape backslash, semicolon and comma, and carry newlines as \n.
    def escape(text)
      text.to_s.gsub(/\r\n|\r|\n/, "\n").gsub(/[\\;,\n]/) { |char| char == "\n" ? "\\n" : "\\#{char}" }
    end

    # Long lines break into 75-octet pieces, each continuation starting with a
    # space, never splitting a multi-byte character.
    def fold(line)
      return line if line.bytesize <= LINE_LIMIT

      pieces = []
      current = +""
      limit = LINE_LIMIT
      line.each_char do |char|
        if current.bytesize + char.bytesize > limit
          pieces << current
          current = +""
          limit = LINE_LIMIT - 1
        end
        current << char
      end
      pieces << current
      pieces.first + pieces.drop(1).map { |piece| "\r\n #{piece}" }.join
    end
end
