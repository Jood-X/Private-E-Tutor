using System.Net;
using ETutor.Application.Abstractions;
using ETutor.Domain.Users;

namespace ETutor.Application.Users;

/// <summary>Account emails in English and Arabic. The code is the only variable part, so there is no injection risk.</summary>
internal static class AccountEmails
{
    public static EmailMessage Build(string to, AccountCodePurpose purpose, string code, string language, string productName)
    {
        var arabic = string.Equals(language, "ar", StringComparison.OrdinalIgnoreCase);
        var minutes = (int)AccountCode.Lifetime.TotalMinutes;
        var (subject, intro, ignore) = (purpose, arabic) switch
        {
            (AccountCodePurpose.VerifyEmail, false) => (
                $"Your {productName} verification code",
                $"Use this code to confirm your email address in {productName}:",
                "If you didn't create an account, you can ignore this email."),
            (AccountCodePurpose.VerifyEmail, true) => (
                $"رمز تأكيد بريدك في {productName}",
                $"استخدم هذا الرمز لتأكيد بريدك الإلكتروني في {productName}:",
                "إذا لم تنشئ حسابًا، يمكنك تجاهل هذه الرسالة."),
            (_, false) => (
                $"Reset your {productName} password",
                $"Use this code to choose a new password in {productName}:",
                "If you didn't ask to reset your password, you can ignore this email. Your password has not changed."),
            (_, true) => (
                $"إعادة تعيين كلمة المرور في {productName}",
                $"استخدم هذا الرمز لاختيار كلمة مرور جديدة في {productName}:",
                "إذا لم تطلب إعادة تعيين كلمة المرور، يمكنك تجاهل هذه الرسالة. لم تتغير كلمة مرورك."),
        };
        var expiry = arabic ? $"ينتهي الرمز خلال {minutes} دقيقة." : $"The code expires in {minutes} minutes.";
        var never = arabic ? "لن نطلب منك هذا الرمز أبدًا." : "We will never ask you for this code.";

        var text = $"{intro}\n\n{code}\n\n{expiry}\n{never}\n\n{ignore}\n";
        var dir = arabic ? "rtl" : "ltr";
        var html =
            $"<!DOCTYPE html><html lang=\"{(arabic ? "ar" : "en")}\" dir=\"{dir}\"><body style=\"font-family:Arial,sans-serif;color:#0f172a\">" +
            $"<p>{Encode(intro)}</p>" +
            $"<p style=\"font-size:28px;font-weight:bold;letter-spacing:6px\" dir=\"ltr\">{Encode(code)}</p>" +
            $"<p>{Encode(expiry)}<br>{Encode(never)}</p><p style=\"color:#475569\">{Encode(ignore)}</p></body></html>";
        return new EmailMessage(to, subject, text, html, arabic ? "ar" : "en");
    }

    private static string Encode(string value) => WebUtility.HtmlEncode(value);
}
