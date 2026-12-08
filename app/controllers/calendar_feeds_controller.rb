# Manages secret tokenized RFC 5545 (.ics) calendar subscription feeds.
# #create and #destroy require authentication; #show is unauthenticated and
# authenticates strictly by SHA-256 token digest + constant-time comparison.
class CalendarFeedsController < ApplicationController
  allow_unauthenticated_access only: :show

  def show
    feed = CalendarFeed.authenticate(params[:token])
    unless feed
      head :not_found
      return
    end

    filename = feed.project ? "cairn-#{feed.project.name.parameterize}.ics" : "cairn-calendar.ics"
    response.headers["Cache-Control"] = "private, no-store"
    send_data feed.to_ics(host: request.base_url),
      type: "text/calendar; charset=utf-8",
      disposition: "inline",
      filename: filename
  end

  def create
    project = params[:project_id].present? ? access.projects.find(params[:project_id]) : nil
    _feed, token = CalendarFeed.issue!(member: Current.member, project: project)
    feed_url = calendar_feed_ics_url(token: token)

    session[:new_calendar_feed_url] = feed_url
    redirect_to(project ? project_calendar_path(project) : calendar_path,
      notice: "Calendar subscription link created. Copy it now; it is shown only once.", status: :see_other)
  end

  def destroy
    feed = Current.member.calendar_feeds.active.find(params[:id])
    project = feed.project
    feed.revoke!(by: Current.member)

    redirect_to(project ? project_calendar_path(project) : calendar_path,
      notice: "Calendar subscription link revoked.", status: :see_other)
  end
end
