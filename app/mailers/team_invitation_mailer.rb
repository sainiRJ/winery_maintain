class TeamInvitationMailer < ApplicationMailer
  def invitation_email(invitation)
    @invitation = invitation
    @team = invitation.team
    @join_url = "#{ENV['FRONTEND_URL']}/login?team_id=#{@team.id}"

    mail(
      to: @invitation.email,
      subject: "You're invited to join #{@team.name} on CuvAide"
    )
  end

  def member_joined_notification(owner, member, team)
    @owner = owner
    @member = member
    @team = team
    mail(
      to: @owner.email,
      subject: "#{@member.name} has joined your team #{@team.name} on CuvAide"
    )
  end
end
