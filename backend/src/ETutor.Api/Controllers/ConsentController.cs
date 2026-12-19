using System.Net;
using ETutor.Api.Configuration;
using ETutor.Application.Users;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace ETutor.Api.Controllers;

/// <summary>
/// The page a guardian opens from the consent email (decision D38): a short explanation and one button. Plain HTML,
/// no scripts, no sign-in; the unguessable token in the link is the only key, and agreeing needs a POST.
/// </summary>
[AllowAnonymous]
[ApiExplorerSettings(IgnoreApi = true)]
[EnableRateLimiting(ServiceCollectionExtensions.AuthRateLimitPolicy)]
[Route("consent/{token}")]
public sealed class ConsentController(GuardianConsentService consents) : Controller
{
    [HttpGet]
    public async Task<ContentResult> Show(string token, CancellationToken cancellationToken)
    {
        var model = await consents.PageAsync(token, cancellationToken);
        return Page(model, confirmed: false);
    }

    [HttpPost]
    [IgnoreAntiforgeryToken] // the token in the URL is the secret; there is no cookie to forge
    public async Task<ContentResult> Confirm(string token, CancellationToken cancellationToken)
    {
        var confirmed = await consents.ConfirmAsync(token, cancellationToken);
        var model = await consents.PageAsync(token, cancellationToken);
        return Page(confirmed ? model : null, confirmed);
    }

    private ContentResult Page(ConsentPageModel? model, bool confirmed)
    {
        Response.Headers.CacheControl = "no-store";
        Response.Headers["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; frame-ancestors 'none'";
        var arabic = model?.Language == "ar";
        string T(string en, string ar) => WebUtility.HtmlEncode(arabic ? ar : en);
        var product = WebUtility.HtmlEncode(model?.ProductName ?? "E-Tutor");

        string body;
        if (model is null)
        {
            body = $"<h1>{T("This link doesn't work", "هذا الرابط لا يعمل")}</h1><p>{T("It may have expired or been replaced. Ask the student to send a new one from the app.", "ربما انتهت صلاحيته أو استُبدل. اطلب من الطالب إرسال رابط جديد من التطبيق.")}</p>";
        }
        else if (model.AlreadyGiven || confirmed)
        {
            body = $"<h1>{T("Thank you", "شكرًا لك")}</h1><p>{T($"{model.StudentName} can now join courses and book lessons in {model.ProductName}.", $"يمكن الآن لـ {model.StudentName} الانضمام إلى المساقات وحجز الحصص في {model.ProductName}.")}</p>";
        }
        else if (model.Expired)
        {
            body = $"<h1>{T("This link has expired", "انتهت صلاحية هذا الرابط")}</h1><p>{T("Ask the student to send a new one from the app.", "اطلب من الطالب إرسال رابط جديد من التطبيق.")}</p>";
        }
        else
        {
            body =
                $"<h1>{T($"Approve {model.StudentName}'s account", $"الموافقة على حساب {model.StudentName}")}</h1>" +
                $"<p>{T($"{model.StudentName} wants to use {model.ProductName} to take courses and private lessons with verified teachers. Because they are under 18, we ask a parent or guardian first.", $"يريد {model.StudentName} استخدام {model.ProductName} لحضور المساقات والحصص الخاصة مع معلمين موثّقين. لأنه دون 18 عامًا، نطلب موافقة أحد الوالدين أو الوصي أولًا.")}</p>" +
                $"<p>{T("We store their name, email, grade and subjects, their learning progress and lesson bookings. Teachers see their name and progress in their own courses. The student can export or delete their data in the app.", "نحفظ اسمه وبريده وصفّه ومواده وتقدّمه في التعلّم وحجوزات الحصص. يرى المعلمون اسمه وتقدّمه في مساقاتهم فقط. يستطيع الطالب تنزيل بياناته أو حذفها من التطبيق.")}</p>" +
                $"<form method=\"post\"><button type=\"submit\">{T("I am their parent or guardian and I agree", "أنا أحد والديه أو الوصي عليه وأوافق")}</button></form>";
        }

        var html =
            $"<!DOCTYPE html><html lang=\"{(arabic ? "ar" : "en")}\" dir=\"{(arabic ? "rtl" : "ltr")}\"><head><meta charset=\"utf-8\">" +
            "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" +
            $"<title>{product}</title><style>body{{font-family:Arial,sans-serif;max-width:36rem;margin:2rem auto;padding:0 1rem;color:#0f172a;line-height:1.5}}" +
            "button{background:#0f766e;color:#fff;border:0;border-radius:12px;padding:14px 20px;font-size:16px;min-height:48px}</style></head>" +
            $"<body>{body}</body></html>";
        return Content(html, "text/html; charset=utf-8");
    }
}
