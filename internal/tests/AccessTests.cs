using System;
using ElisInternal;
class Fake : IElisGateway {
    public bool member=true, active=true, failing=false;
    public Guid id=Guid.NewGuid();
    public MemberTicket Login(string u,string p) {return u=="test"&&p=="fictional"?new MemberTicket {TicketId=id,UserId=7,Active=active}:null;}
    public MemberTicket Check(Guid t){if(failing)throw new Exception();return new MemberTicket{TicketId=id,UserId=7,Active=active};}
    public bool IsMember(int n){return member&&n==7;}
    public void Close(Guid g){}
}
class Test {
    static void Assert(bool c,string name){if(!c)throw new Exception(name);}
    static void Main(){
        var f=new Fake();var time=new DateTime(2026,1,1,0,0,0,DateTimeKind.Utc);var a=new MemberAccess(f,()=>time);
        Assert(a.Authorize(null)==Authorization.Denied,"no cookie");
        Assert(a.Login("test","wrong")==null,"bad password");
        f.member=false;Assert(a.Login("test","fictional")==null,"valid non-member denied");
        f.member=true;var token=a.Login("test","fictional");Assert(MemberAccess.ValidToken(token)&&a.Authorize(token)==Authorization.Allowed,"valid member");
        Assert(a.Authorize(MemberAccess.Token())==Authorization.Denied,"unknown token");
        f.failing=true;Assert(a.Authorize(token)==Authorization.Unavailable,"ELIS failure");f.failing=false;
        f.member=false;Assert(a.Authorize(token)==Authorization.Denied,"membership revoked");f.member=true;Assert(a.Authorize(token)==Authorization.Denied,"revoked cookie not restored");
        token=a.Login("test","fictional");f.active=false;Assert(a.Authorize(token)==Authorization.Denied,"ticket inactive");
        f.active=true;token=a.Login("test","fictional");a.Logout(token);Assert(a.Authorize(token)==Authorization.Denied,"logout");
        token=a.Login("test","fictional");time=time.AddMinutes(25);Assert(a.Authorize(token)==Authorization.Denied,"session inactivity");
        token=a.Login("test","fictional");for(int i=0;i<24;i++){time=time.AddMinutes(20); var result=a.Authorize(token);Assert(result==(i==23?Authorization.Denied:Authorization.Allowed),"absolute expiry");}
        for(int i=0;i<6;i++)Assert(a.CanAttempt("192.0.2.1"),"rate limit within bound");Assert(!a.CanAttempt("192.0.2.1"),"rate limit");
        time=time.AddMinutes(1);Assert(a.CanAttempt("192.0.2.1"),"rate limit recovers");
        Assert(MemberAccess.EqualToken(token,token)&&!MemberAccess.EqualToken(token,MemberAccess.Token()),"CSRF token");
        Console.WriteLine("PASS: existing ELIS identity, group membership, revoked/expired sessions, rate limit, CSRF, fail closed");
    }
}
