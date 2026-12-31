using System;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Text;

namespace ElisInternal {
    // All credentials and tickets stay on the ELIS host. Never write these to a log or to disk.
    public sealed class MemberTicket {
        public Guid TicketId;
        public int UserId;
        public bool Active;
    }
    public interface IElisGateway {
        MemberTicket Login(string login, string password);
        MemberTicket Check(Guid ticket);
        bool IsMember(int id);
        void Close(Guid ticket);
    }
    public enum Authorization { Allowed, Denied, Unavailable }
    public sealed class MemberSession {
        public readonly Guid Ticket;
        public readonly int UserId;
        public readonly DateTime Created;
        public DateTime LastSeen;
        public MemberSession(MemberTicket ticket, DateTime now) {
            Ticket=ticket.TicketId; UserId=ticket.UserId; Created=LastSeen=now;
        }
    }
    public sealed class MemberAccess {
        readonly IElisGateway gateway;
        readonly Func<DateTime> clock;
        readonly object sync=new object();
        readonly Dictionary<string, MemberSession> sessions=new Dictionary<string, MemberSession>(StringComparer.Ordinal);
        readonly Dictionary<string, Queue<DateTime>> attempts=new Dictionary<string,Queue<DateTime>>(StringComparer.Ordinal);
        readonly Queue<DateTime> allAttempts=new Queue<DateTime>();
        public MemberAccess(IElisGateway g, Func<DateTime> now) { gateway=g; clock=now; }
        public static string Token() {
            byte[] b=new byte[32]; using(var r=RandomNumberGenerator.Create()) r.GetBytes(b);
            return Convert.ToBase64String(b).TrimEnd('=').Replace('+','-').Replace('/','_');
        }
        public static bool ValidToken(string s) {
            if(s==null||s.Length!=43) return false;
            foreach(char c in s) if(!(c>='a'&&c<='z'||c>='A'&&c<='Z'||c>='0'&&c<='9'||c=='-'||c=='_')) return false;
            return true;
        }
        public static bool EqualToken(string a,string b) {
            if(!ValidToken(a)||!ValidToken(b)) return false;
            int diff=0; for(int i=0;i<43;i++) diff|=a[i]^b[i]; return diff==0;
        }
        static string Hash(string s) {
            using(var h=SHA256.Create()) return Convert.ToBase64String(h.ComputeHash(Encoding.ASCII.GetBytes(s)));
        }
        static bool Valid(MemberTicket t) { return t!=null && t.Active && t.UserId>0&&t.TicketId!=Guid.Empty; }
        static bool Expired(MemberSession s, DateTime when) { return when-s.Created>=TimeSpan.FromHours(8)||when-s.LastSeen>=TimeSpan.FromMinutes(25); }
        static void Trim(Queue<DateTime> q,DateTime now) { while(q.Count>0 && now-q.Peek()>=TimeSpan.FromMinutes(1)) q.Dequeue(); }
        public bool CanAttempt(string ip) {
            lock(sync) {
                var now=clock(); Trim(allAttempts,now);
                if(allAttempts.Count>=60) return false;
                var remove=new List<string>();
                foreach(var entry in attempts){Trim(entry.Value,now);if(entry.Value.Count==0)remove.Add(entry.Key);}
                foreach(var key in remove) attempts.Remove(key);
                Queue<DateTime> q;
                if(!attempts.TryGetValue(ip,out q)){
                    if(attempts.Count>=1000)return false; q=new Queue<DateTime>(); attempts.Add(ip,q);
                }
                if(q.Count>=6)return false; q.Enqueue(now); allAttempts.Enqueue(now); return true;
            }
        }
        public string Login(string user,string password) {
            if(String.IsNullOrWhiteSpace(user)||user.Length>128||String.IsNullOrEmpty(password)||password.Length>256)return null;
            MemberTicket t=null;
            try {
                t=gateway.Login(user,password);
                if(!Valid(t)||!gateway.IsMember(t.UserId)){if(Valid(t))TryClose(t.TicketId);return null;}
                lock(sync){
                    var now=clock(); var dead=new List<string>();
                    foreach(var p in sessions) if(Expired(p.Value,now))dead.Add(p.Key);
                    foreach(var k in dead)sessions.Remove(k);
                    if(sessions.Count>=256){TryClose(t.TicketId);return null;}
                    string token=Token(); sessions.Add(Hash(token),new MemberSession(t,now));return token;
                }
            } catch { if(Valid(t))TryClose(t.TicketId);return null; }
        }
        public Authorization Authorize(string token) {
            if(!ValidToken(token))return Authorization.Denied;
            string key=Hash(token); MemberSession s;
            lock(sync) {
                if(!sessions.TryGetValue(key,out s))return Authorization.Denied;
                if(Expired(s,clock())){sessions.Remove(key);return Authorization.Denied;}
            }
            try{
                var t=gateway.Check(s.Ticket);
                if(!Valid(t)||t.TicketId!=s.Ticket||t.UserId!=s.UserId||!gateway.IsMember(s.UserId)){
                    lock(sync)sessions.Remove(key); TryClose(s.Ticket);return Authorization.Denied;
                }
                lock(sync){
                    MemberSession current;
                    if(!sessions.TryGetValue(key,out current)||!Object.ReferenceEquals(s,current)||Expired(s,clock())){sessions.Remove(key);return Authorization.Denied;}
                    s.LastSeen=clock(); return Authorization.Allowed;
                }
            } catch { return Authorization.Unavailable; }
        }
        public void Logout(string token) {
            if(!ValidToken(token))return; MemberSession s;
            lock(sync){string k=Hash(token);if(!sessions.TryGetValue(k,out s))return;sessions.Remove(k);}
            TryClose(s.Ticket);
        }
        void TryClose(Guid id){try{gateway.Close(id);}catch{}}
    }
}
