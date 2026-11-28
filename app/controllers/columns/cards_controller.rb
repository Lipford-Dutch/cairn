# Adding a card at the bottom of a column.
class Columns::CardsController < ApplicationController
  include ProjectScoped

  def create
    column = Column.in_project(@project).find(params[:column_id])
    card = column.add_card(by: Current.member, title: params.expect(card: [ :title ])[:title])
    flash[:alert] = card.errors.full_messages.to_sentence unless card.persisted?
    redirect_to project_board_path(@project, column.board, anchor: helpers.dom_id(column)), status: :see_other
  end
end
