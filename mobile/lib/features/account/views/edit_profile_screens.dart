import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/failure_messages.dart';
import '../../../design_system/components/app_choice_pill.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_notice.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../app_mode/controllers/app_mode_cubit.dart';
import '../../auth/controllers/session_cubit.dart';
import '../../auth/controllers/study_details_cubit.dart';
import '../../auth/models/app_user.dart';
import '../../auth/models/credential_rules.dart';
import '../../auth/views/study_details_screen.dart';
import '../../auth/views/widgets/form_errors.dart';
import '../../content/views/content_labels.dart';
import '../../onboarding/models/catalog_models.dart';
import '../../settings/controllers/language_cubit.dart';
import '../../settings/models/app_language.dart';
import '../controllers/account_cubits.dart';
import '../models/account_repository.dart';

const _maxBioLength = 2000;

/// Pops with a confirmation once a [ProfileSaveCubit] has saved.
void _popWhenSaved(BuildContext context, SaveState state) {
  if (!state.saved) return;
  showMessage(context, AppLocalizations.of(context).accountSaved);
  context.pop();
}

// ---------------------------------------------------------------------------
// Name, language and country

class EditProfileScreen extends StatelessWidget {
  const EditProfileScreen({required this.createSave, required this.createCountries, super.key});

  final ProfileSaveCubit Function() createSave;
  final CountryOptionsCubit Function() createCountries;

  @override
  Widget build(BuildContext context) {
    final user = context.read<SessionCubit>().state.user;
    if (user == null) return const SizedBox.shrink();
    return MultiBlocProvider(
      providers: [BlocProvider(create: (_) => createSave()), BlocProvider(create: (_) => createCountries()..load())],
      child: _EditProfileView(user: user),
    );
  }
}

class _EditProfileView extends StatefulWidget {
  const _EditProfileView({required this.user});

  final AppUser user;

  @override
  State<_EditProfileView> createState() => _EditProfileViewState();
}

class _EditProfileViewState extends State<_EditProfileView> {
  late final _name = TextEditingController(text: widget.user.displayName);
  late AppLanguage _language = AppLanguage.fromCode(widget.user.preferredLanguage);
  late String _countryCode = widget.user.countryCode;
  late String _timeZoneId = widget.user.timeZoneId;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _chooseCountry(Country country) => setState(() {
    if (country.isoCode == _countryCode) return;
    _countryCode = country.isoCode;
    // Lesson times follow the country's time zone (every supported country has one).
    _timeZoneId = country.isoCode == widget.user.countryCode ? widget.user.timeZoneId : country.defaultTimeZoneId;
  });

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final save = context.read<ProfileSaveCubit>();
    final problems = {if (CredentialRules.displayName(_name.text) case final problem?) 'displayName': problem};
    if (problems.isNotEmpty) {
      save.invalid(problems);
      return;
    }
    final language = _language;
    final languages = context.read<LanguageCubit>();
    await save.save(
      (repository) => repository.updateProfile(
        ProfileUpdate(
          displayName: _name.text,
          preferredLanguage: language.code,
          timeZoneId: _timeZoneId,
          countryCode: _countryCode,
        ),
      ),
    );
    // The profile language is the app's language.
    if (save.state.saved) await languages.select(language);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final form = context.watch<ProfileSaveCubit>().state.form;
    final countries = context.watch<CountryOptionsCubit>().state;
    // Single-teacher mode (D43): everyone is in the one country, so it isn't offered.
    final singleTeacher = context.select((AppModeCubit cubit) => cubit.isSingleTeacher);
    return BlocListener<ProfileSaveCubit, SaveState>(
      listener: _popWhenSaved,
      child: AppFlowScaffold(
        title: l10n.accountEditProfile,
        primaryAction: AppPrimaryButton(label: l10n.accountSave, busy: form.isSubmitting, onPressed: _save),
        children: [
          FormFailureBanner(form: form, fields: const {'displayName'}),
          AppTextField(
            label: l10n.fieldName,
            controller: _name,
            error: fieldError(l10n, form, 'displayName'),
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.name],
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(l10n.settingsLanguage, style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final language in AppLanguage.values)
                AppChoicePill(
                  label: language.nativeName,
                  selected: language == _language,
                  onPressed: () => setState(() => _language = language),
                ),
            ],
          ),
          if (!singleTeacher) ...[
            const SizedBox(height: AppSpacing.xl),
            Text(l10n.profileCountry, style: textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            if (countries.failure case final failure?)
              AppErrorState(
                message: failure.localizedMessage(l10n),
                retryLabel: l10n.commonRetry,
                onRetry: context.read<CountryOptionsCubit>().load,
              )
            else if (countries.countries.isEmpty)
              const AppSkeletonList(itemCount: 1, itemHeight: AppSizes.minTouchTarget)
            else
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final country in countries.countries)
                    AppChoicePill(
                      label: country.name,
                      selected: country.isoCode == _countryCode,
                      onPressed: () => _chooseCountry(country),
                    ),
                ],
              ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                const Icon(Icons.public, size: AppSizes.iconMd, color: AppColors.inkMuted),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    l10n.accountTimeZoneNote(_timeZoneId),
                    style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted),
                  ),
                ),
              ],
            ),
            if (_countryCode != widget.user.countryCode && widget.user.role == UserRole.student) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(l10n.accountCountryStudyNote, style: textTheme.bodyMedium?.copyWith(color: AppColors.onAccentSoft)),
            ],
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Teacher: headline, bio, accepting students

class EditTeachingScreen extends StatelessWidget {
  const EditTeachingScreen({required this.createSave, super.key});

  final ProfileSaveCubit Function() createSave;

  @override
  Widget build(BuildContext context) {
    final teacher = context.read<SessionCubit>().state.user?.teacher;
    if (teacher == null) return const SizedBox.shrink();
    return BlocProvider(create: (_) => createSave(), child: _EditTeachingView(teacher: teacher));
  }
}

class _EditTeachingView extends StatefulWidget {
  const _EditTeachingView({required this.teacher});

  final TeacherInfo teacher;

  @override
  State<_EditTeachingView> createState() => _EditTeachingViewState();
}

class _EditTeachingViewState extends State<_EditTeachingView> {
  late final _headline = TextEditingController(text: widget.teacher.headline);
  late final _bio = TextEditingController(text: widget.teacher.bio);
  late bool _accepting = widget.teacher.isAcceptingStudents;

  @override
  void dispose() {
    _headline.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _save() {
    FocusScope.of(context).unfocus();
    final save = context.read<ProfileSaveCubit>();
    final problems = {if (CredentialRules.headline(_headline.text) case final problem?) 'headline': problem};
    if (problems.isNotEmpty) {
      save.invalid(problems);
      return;
    }
    save.save(
      (repository) => repository.updateTeaching(
        TeachingUpdate(headline: _headline.text, bio: _bio.text, isAcceptingStudents: _accepting),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final form = context.watch<ProfileSaveCubit>().state.form;
    return BlocListener<ProfileSaveCubit, SaveState>(
      listener: _popWhenSaved,
      child: AppFlowScaffold(
        title: l10n.accountEditTeaching,
        primaryAction: AppPrimaryButton(label: l10n.accountSave, busy: form.isSubmitting, onPressed: _save),
        children: [
          FormFailureBanner(form: form, fields: const {'headline', 'bio'}),
          AppTextField(
            label: l10n.fieldHeadline,
            helper: l10n.fieldHeadlineHelper,
            controller: _headline,
            error: fieldError(l10n, form, 'headline'),
            maxLength: CredentialRules.maxHeadlineLength,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppTextField(
            label: l10n.accountBio,
            helper: l10n.accountBioHelper,
            controller: _bio,
            error: fieldError(l10n, form, 'bio'),
            keyboardType: TextInputType.multiline,
            maxLines: 8,
            maxLength: _maxBioLength,
          ),
          const SizedBox(height: AppSpacing.md),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.accountAccepting),
            subtitle: Text(l10n.accountAcceptingHelper),
            value: _accepting,
            onChanged: (value) => setState(() => _accepting = value),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Student: grade, stream and subjects within their curriculum

class EditStudyScreen extends StatelessWidget {
  const EditStudyScreen({
    required this.createSave,
    required this.createCurriculum,
    required this.createChoices,
    super.key,
  });

  final ProfileSaveCubit Function() createSave;
  final StudyCurriculumCubit Function(AppUser user) createCurriculum;
  final StudyDetailsCubit Function(Curriculum curriculum) createChoices;

  @override
  Widget build(BuildContext context) {
    final user = context.read<SessionCubit>().state.user;
    final study = user?.student;
    if (user == null || study == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => createSave()),
        BlocProvider(create: (_) => createCurriculum(user)..load()),
      ],
      child: BlocBuilder<StudyCurriculumCubit, StudyCurriculumState>(
        builder: (context, state) {
          final curriculum = state.curriculum;
          if (curriculum == null) {
            return AppFlowScaffold(
              title: l10n.accountEditStudy,
              primaryAction: const SizedBox.shrink(),
              children: [
                if (state.failure case final failure?)
                  AppErrorState(
                    message: failure.localizedMessage(l10n),
                    retryLabel: l10n.commonRetry,
                    onRetry: context.read<StudyCurriculumCubit>().load,
                  )
                else if (state.missing)
                  AppEmptyState(icon: Icons.school_outlined, message: l10n.accountCurriculumMissing)
                else
                  const AppSkeletonList(itemCount: 3, itemHeight: AppSizes.minTouchTarget),
              ],
            );
          }
          return BlocProvider(
            create:
                (_) => createChoices(curriculum)
                  ..preselect(gradeLevelId: study.gradeLevelId, streamId: study.streamId, subjectIds: study.subjectIds),
            child: _EditStudyView(curriculum: curriculum),
          );
        },
      ),
    );
  }
}

class _EditStudyView extends StatelessWidget {
  const _EditStudyView({required this.curriculum});

  final Curriculum curriculum;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final choices = context.watch<StudyDetailsCubit>().state;
    final save = context.watch<ProfileSaveCubit>().state;
    return BlocListener<ProfileSaveCubit, SaveState>(
      listener: _popWhenSaved,
      child: AppFlowScaffold(
        title: l10n.accountEditStudy,
        subtitle: curriculum.name,
        primaryAction: AppPrimaryButton(
          label: l10n.accountSave,
          busy: save.form.isSubmitting,
          onPressed:
              choices.canContinue
                  ? () => context.read<ProfileSaveCubit>().save(
                    (repository) => repository.updateStudy(
                      StudentStudy(
                        curriculumId: curriculum.id,
                        gradeLevelId: choices.gradeLevelId!,
                        streamId: choices.streamId,
                        subjectIds: choices.subjectIds.toList()..sort(),
                      ),
                    ),
                  )
                  : null,
        ),
        children: [
          FormFailureBanner(form: save.form, fields: const {}),
          AppNotice(message: l10n.accountCurriculumFixed, icon: Icons.lock_outline_rounded),
          const SizedBox(height: AppSpacing.lg),
          const StudyChoices(),
        ],
      ),
    );
  }
}
