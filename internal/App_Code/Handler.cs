using System;
using System.IO;
using System.Configuration;
using System.Globalization;
using System.Collections.Generic;
using System.Web;
using System.Web.Script.Serialization;

namespace ElisInternal {
    public sealed class Handler : IHttpHandler {
        const string AuthCookie="__Host-elis-member", CsrfCookie="__Host-elis-csrf";
        static readonly Lazy<MemberAccess> Auth=new Lazy<MemberAccess>(()=>new MemberAccess(new ElisGateway(),()=>DateTime.UtcNow));
        public bool IsReusable {get{return true;}}
        static string Origin {get{return ConfigurationManager.AppSettings["ExpectedOrigin"];}}
        static string Cookie(HttpRequest r,string name) { var c=r.Cookies[name];return c==null?null:c.Value; }
        static void SetCookie(HttpContext c,string name,string token,bool expired=false) {
            var cookie=new HttpCookie(name,token ?? ""){Path="/",Secure=true,HttpOnly=true,SameSite=SameSiteMode.Strict};
            if(expired)cookie.Expires=DateTime.UtcNow.AddDays(-1);
            c.Response.Cookies.Set(cookie);
        }
        static void Headers(HttpResponse r) {
            r.TrySkipIisCustomErrors=true;
            r.Cache.SetCacheability(HttpCacheability.NoCache);r.Cache.SetNoStore();r.Cache.SetExpires(DateTime.UtcNow.AddDays(-1));
            r.Headers["Pragma"]="no-cache";// Same-origin forms must send their Origin; no referrer is sent to any external origin.
            r.Headers["Referrer-Policy"]="same-origin";
            r.Headers["X-Frame-Options"]="DENY";
            r.Headers["Content-Security-Policy"]="default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'";
            r.Headers["X-Content-Type-Options"]="nosniff";r.Headers["X-Robots-Tag"]="noindex, nofollow, noarchive";
        }
        static void JsonError(HttpContext c,int status) {
            c.Response.StatusCode=status;c.Response.ContentType="application/json; charset=utf-8";c.Response.Write("{\"error\":\"Status nicht verfügbar\"}");
        }
        static void Html(HttpContext c,string content,bool internalView) {
            c.Response.ContentType="text/html; charset=utf-8";
            c.Response.Write("<!doctype html><html lang=\"de-AT\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta name=\"robots\" content=\"noindex,nofollow,noarchive\"><title>Mitgliederbereich | FF Kleinraming</title><link rel=\"stylesheet\" href=\"status.css\">"+(internalView?"<script defer src=\"status.js\"></script>":"")+"</head><body"+(internalView?" data-audience=\"internal\"":"")+"><header><p>Freiwillige Feuerwehr · Intern</p><h1>Kleinraming</h1></header><main>"+content+"<p><a href=\"/einsatzstatus/index.html\">← Öffentlicher Einsatzstatus</a></p></main></body></html>");
        }
        static string Csrf(HttpContext c) {string token=MemberAccess.Token();SetCookie(c,CsrfCookie,token);return token;}
        static void LoginForm(HttpContext c,string error) {
            Html(c,"<p class=\"eyebrow\">Mitgliederbereich</p><section class=\"card login-card\"><h2>Mit ELIS anmelden</h2><p>Nur für berechtigte Mitglieder der FF Kleinraming. Verwende deine bestehenden ELIS-Zugangsdaten.</p>"+(error==null?"":"<p class=\"login-error\" role=\"alert\">"+HttpUtility.HtmlEncode(error)+"</p>")+"<form method=\"post\" action=\"index.ashx\"><input type=\"hidden\" name=\"action\" value=\"login\"><input type=\"hidden\" name=\"csrf\" value=\""+Csrf(c)+"\"><label for=\"login\">ELIS-Benutzername</label><input id=\"login\" name=\"login\" autocomplete=\"username\" maxlength=\"128\" required><label for=\"password\">ELIS-Passwort</label><input id=\"password\" name=\"password\" type=\"password\" autocomplete=\"current-password\" maxlength=\"256\" required><button type=\"submit\">Anmelden</button></form></section>",false);
        }
        static void InternalPage(HttpContext c) {
            Html(c,"<div class=\"member-bar\"><p class=\"eyebrow\">Interner Einsatzstatus</p><form method=\"post\" action=\"index.ashx\"><input type=\"hidden\" name=\"action\" value=\"logout\"><input type=\"hidden\" name=\"csrf\" value=\""+Csrf(c)+"\"><button type=\"submit\">Abmelden</button></form></div><section class=\"card\" data-state=\"unavailable\" aria-live=\"polite\" aria-atomic=\"true\" id=\"status-card\"><span class=\"badge\" id=\"status-badge\">Status nicht verfügbar</span><div id=\"incident-list\"><h2>Keine aktuelle Statusinformation</h2><p>Verbindung zu ELIS wird geprüft.</p></div></section><p id=\"status-meta\" class=\"meta\">Stand: noch nicht verfügbar</p><p class=\"notice\">Nur für berechtigte Feuerwehrmitglieder. Nicht zur Alarmierung oder als Nachweis der Einsatzbereitschaft. Keine Weitergabe an Dritte. Bei einem Notfall wähle <strong>122</strong>.</p>",true);
        }
        static void RedirectHome(HttpContext c){c.Response.StatusCode=303;c.Response.RedirectLocation="index.ashx";}
        static bool ValidPost(HttpContext c) {
            var r=c.Request;
            if(r.ContentLength<0||r.ContentLength>8192||r.ContentType==null||!r.ContentType.StartsWith("application/x-www-form-urlencoded",StringComparison.OrdinalIgnoreCase))return false;
            string origin=r.Headers["Origin"], fetch=r.Headers["Sec-Fetch-Site"];
            if(!String.IsNullOrEmpty(origin)&&!String.Equals(origin,Origin,StringComparison.Ordinal))return false;
            if(!String.IsNullOrEmpty(fetch)&&fetch!="same-origin"&&fetch!="none")return false;
            return MemberAccess.EqualToken(Cookie(r,CsrfCookie),r.Unvalidated.Form["csrf"]);
        }
        static void Status(HttpContext c) {
            if(ConfigurationManager.AppSettings["PrivateDataEnabled"]!="true"){JsonError(c,503);return;}
            try {
                string p=ConfigurationManager.AppSettings["SnapshotPath"];
                if(!String.Equals(p,@"C:\ProgramData\ELIS-Live-Status-Internal\status.json",StringComparison.OrdinalIgnoreCase)){JsonError(c,503);return;}
                string json;
                using(var fs=new FileStream(p,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete)) {
                    if(fs.Length<=0||fs.Length>262144){JsonError(c,503);return;}
                    using(var sr=new StreamReader(fs))json=sr.ReadToEnd();
                }
                var ser=new JavaScriptSerializer {MaxJsonLength=262144,RecursionLimit=20};
                var data=ser.Deserialize<Dictionary<string,object>>(json);
                if(data==null||data.Count!=5||!data.ContainsKey("checkedAt")||!data.ContainsKey("version")||!data.ContainsKey("incidents")||!data.ContainsKey("florianStation")||!data.ContainsKey("state")){JsonError(c,503);return;}
                DateTimeOffset check;
                if(!DateTimeOffset.TryParse(Convert.ToString(data["checkedAt"],CultureInfo.InvariantCulture),CultureInfo.InvariantCulture,DateTimeStyles.None,out check)||Math.Abs((DateTimeOffset.UtcNow-check).TotalSeconds)>120){JsonError(c,503);return;}
                c.Response.ContentType="application/json; charset=utf-8";
                c.Response.Write(json);
            } catch {JsonError(c,503);}
        }
        public void ProcessRequest(HttpContext c) {
            Headers(c.Response);
            try {
                var r=c.Request;
                if(!r.IsSecureConnection||!String.Equals(r.Url.GetLeftPart(UriPartial.Authority),Origin,StringComparison.OrdinalIgnoreCase)){JsonError(c,403);return;}
                if(ConfigurationManager.AppSettings["InternalEnabled"]!="true"){JsonError(c,503);return;}
                string token=Cookie(r,AuthCookie), view=r.QueryString["view"];
                if(r.HttpMethod=="POST"&&String.IsNullOrEmpty(view)){
                    if(!ValidPost(c)){JsonError(c,403);return;}
                    SetCookie(c,CsrfCookie,"",true);
                    string action=r.Unvalidated.Form["action"];
                    if(action=="logout"){Auth.Value.Logout(token);SetCookie(c,AuthCookie,"",true);RedirectHome(c);return;}
                    if(action!="login"){JsonError(c,400);return;}
                    if(!Auth.Value.CanAttempt(r.UserHostAddress??"unknown")){c.Response.StatusCode=429;LoginForm(c,"Zu viele Anmeldeversuche. Bitte später nochmals versuchen.");return;}
                    Auth.Value.Logout(token);SetCookie(c,AuthCookie,"",true);
                    string created=Auth.Value.Login(r.Unvalidated.Form["login"],r.Unvalidated.Form["password"]);
                    if(created==null){c.Response.StatusCode=401;LoginForm(c,"Anmeldung nicht möglich. Prüfe deine Zugangsdaten und Berechtigung.");return;}
                    SetCookie(c,AuthCookie,created);RedirectHome(c);return;
                }
                if(r.HttpMethod!="GET"){JsonError(c,405);return;}
                if(!String.IsNullOrEmpty(view)&&view!="status"){JsonError(c,404);return;}
                Authorization authorization=Auth.Value.Authorize(token);
                if(authorization==Authorization.Unavailable){JsonError(c,503);return;}
                if(authorization==Authorization.Denied){
                    SetCookie(c,AuthCookie,"",true);
                    if(view=="status"){JsonError(c,401);return;}
                    LoginForm(c,null);return;
                }
                if(view=="status"){Status(c);return;}
                InternalPage(c);
            } catch {JsonError(c,503);}
        }
    }
}
