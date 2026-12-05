# frozen_string_literal: true

# Application routes use the parameterized name as their identity.
class ApplicationNames
  def self.error(name, existing)
    slug = name.parameterize
    return "Application name \"#{name}\" must contain letters or numbers." if slug.empty?

    other = existing.find { |candidate| candidate != name && candidate.parameterize == slug }
    "Application name \"#{name}\" has the same URL as \"#{other}\"." if other
  end

  def self.registered(project, except_repository: nil)
    project.repositories.where.not(id: except_repository).pluck(:name) +
      project.application_repositories.distinct.pluck(:application)
  end
end
